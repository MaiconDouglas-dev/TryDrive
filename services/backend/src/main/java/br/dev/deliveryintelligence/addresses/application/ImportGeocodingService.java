package br.dev.deliveryintelligence.addresses.application;

import java.math.BigDecimal;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import br.dev.deliveryintelligence.addresses.ImportGeocoding;
import br.dev.deliveryintelligence.addresses.domain.AddressMemory;
import br.dev.deliveryintelligence.addresses.domain.GeoStatus;
import br.dev.deliveryintelligence.addresses.domain.ImportBatch;
import br.dev.deliveryintelligence.addresses.domain.ImportLine;
import br.dev.deliveryintelligence.addresses.domain.LineCandidate;
import br.dev.deliveryintelligence.addresses.infra.AddressMemoryRepository;
import br.dev.deliveryintelligence.addresses.infra.ImportBatchRepository;
import br.dev.deliveryintelligence.platform.ConflictException;
import br.dev.deliveryintelligence.platform.NotFoundException;
import br.dev.deliveryintelligence.platform.Uuid7;

/** Estado geográfico das linhas importadas e memória privada (ver {@link ImportGeocoding}). Nunca loga endereços. */
@Service
class ImportGeocodingService implements ImportGeocoding {

	private final ImportBatchRepository batches;

	private final AddressMemoryRepository memories;

	private final JdbcClient jdbc;

	private final Clock clock;

	ImportGeocodingService(ImportBatchRepository batches, AddressMemoryRepository memories, JdbcClient jdbc, Clock clock) {
		this.batches = batches;
		this.memories = memories;
		this.jdbc = jdbc;
		this.clock = clock;
	}

	@Override
	@Transactional
	public List<PendingLine> claim(int max, Duration staleAfter, int maxAttempts) {
		Instant now = clock.instant();
		return jdbc.sql("""
				WITH c AS (
				  SELECT l.id FROM import_line l JOIN import_batch b ON b.id = l.batch_id
				  WHERE b.committed_route_id IS NULL AND l.resolution <> 'IGNORED' AND l.geo_attempts < :maxAttempts
				    AND l.geo_status IN ('PENDING', 'PROCESSING')
				    AND (l.geo_claimed_at IS NULL OR l.geo_claimed_at < :stale)
				  ORDER BY l.geo_claimed_at NULLS FIRST, b.created_at, l.line_no
				  LIMIT :max
				  FOR UPDATE OF l SKIP LOCKED)
				UPDATE import_line SET geo_status = 'PROCESSING', geo_claimed_at = :now
				WHERE id IN (SELECT id FROM c)
				RETURNING id, user_id, geo_claimed_at, street, number, complement, district, city, state, postal_code""")
			.param("max", max)
			.param("maxAttempts", maxAttempts)
			.param("stale", java.sql.Timestamp.from(now.minus(staleAfter)))
			.param("now", java.sql.Timestamp.from(now))
			.query((rs, i) -> {
				String street = rs.getString("street");
				String number = rs.getString("number");
				String complement = rs.getString("complement");
				String district = rs.getString("district");
				String city = rs.getString("city");
				String state = rs.getString("state");
				String cep = rs.getString("postal_code");
				return new PendingLine(rs.getObject("id", UUID.class), rs.getObject("user_id", UUID.class),
						rs.getTimestamp("geo_claimed_at").toInstant(),
						ImportLine.inputKeyOf(street, number, complement, district, city, state, cep),
						ImportLine.addressKeyOf(street, number, district, city, state, cep), street, number, complement, district, city,
						state, cep);
			})
			.list();
	}

	@Override
	@Transactional
	public boolean record(UUID lineId, String inputKey, Instant claimedAt, Outcome outcome) {
		return batches.findByLineId(lineId).map(batch -> {
			UUID userId = batch.getUserId();
			List<LineCandidate> candidates = new ArrayList<>();
			for (int i = 0; i < outcome.candidates().size(); i++) {
				Candidate c = outcome.candidates().get(i);
				candidates.add(new LineCandidate(userId, i, c.lat(), c.lng(), c.precision(), c.confidence(),
						c.matchedStreet(), c.matchedNumber(), c.postalCode(), c.locality(), c.reasons(), c.provider()));
			}
			boolean recorded = batch.recordGeocoding(lineId, inputKey, claimedAt, GeoStatus.valueOf(outcome.status().name()),
					candidates, outcome.provider(), outcome.dataset(), outcome.snapM(), outcome.reasons(), clock.instant());
			batches.saveAndFlush(batch);
			return recorded;
		}).orElse(false);
	}

	@Override
	@Transactional
	public boolean retryLater(UUID lineId, String inputKey, Instant claimedAt, String errorCode, int maxAttempts) {
		return batches.findByLineId(lineId).map(batch -> {
			boolean done = batch.retryGeocodingLater(lineId, inputKey, claimedAt, errorCode, maxAttempts, clock.instant());
			batches.saveAndFlush(batch);
			return done;
		}).orElse(false);
	}

	@Override
	@Transactional
	public int failExhausted(int maxAttempts, Duration staleAfter) {
		Instant now = clock.instant();
		return jdbc.sql("""
				UPDATE import_line l SET geo_status = 'FAILED', geo_claimed_at = NULL, geo_updated_at = :now
				FROM import_batch b
				WHERE b.id = l.batch_id AND b.committed_route_id IS NULL
				  AND l.geo_status IN ('PENDING', 'PROCESSING') AND l.geo_attempts >= :maxAttempts
				  AND (l.geo_claimed_at IS NULL OR l.geo_claimed_at < :stale)""")
			.param("maxAttempts", maxAttempts)
			.param("stale", java.sql.Timestamp.from(now.minus(staleAfter)))
			.param("now", java.sql.Timestamp.from(now))
			.update();
	}

	@Override
	@Transactional
	public void retryFailed(UUID userId, UUID batchId) {
		ImportBatch batch = owned(userId, batchId);
		batch.reopenFailedGeocoding(clock.instant());
		batches.saveAndFlush(batch);
	}

	@Override
	@Transactional
	public Optional<Remembered> remembered(UUID userId, String addressKey, String complement, boolean hasPostalCode) {
		return memories.findByUserIdAndAddressKeyAndInvalidatedAtIsNull(userId, addressKey).map(m -> {
			m.used(clock.instant());
			memories.saveAndFlush(m);
			// Só é aplicada sozinha quando não pode ser outro lugar (CTO REVIEW 006, Missão 3).
			List<String> doubts = new ArrayList<>();
			if (!hasPostalCode) {
				doubts.add("NO_POSTAL_CODE");
			}
			if (!m.getComplementKey().equals(ImportLine.complementKeyOf(complement))) {
				doubts.add("COMPLEMENT_DIFFERS");
			}
			return new Remembered(m.getLat().doubleValue(), m.getLng().doubleValue(), m.getEntrance(), doubts);
		});
	}

	@Override
	@Transactional
	public boolean recordMemory(UUID lineId, String inputKey, Instant claimedAt, Remembered memory) {
		return batches.findByLineId(lineId).map(batch -> {
			boolean done = batch.recordMemory(lineId, inputKey, claimedAt, BigDecimal.valueOf(memory.lat()),
					BigDecimal.valueOf(memory.lng()), memory.entrance(), clock.instant());
			batches.saveAndFlush(batch);
			return done;
		}).orElse(false);
	}

	@Override
	@Transactional(readOnly = true)
	public void requireLine(UUID userId, UUID batchId, int lineNo) {
		owned(userId, batchId).line(lineNo);
	}

	@Override
	@Transactional(readOnly = true)
	public CandidatePoint candidate(UUID userId, UUID batchId, int lineNo, int rank) {
		LineCandidate c = owned(userId, batchId).line(lineNo).candidate(rank)
			.orElseThrow(() -> new NotFoundException("Candidate"));
		return new CandidatePoint(c.getLat().doubleValue(), c.getLng().doubleValue());
	}

	@Override
	@Transactional
	public LineLocation selectCandidate(UUID userId, UUID batchId, int lineNo, int rank, Double snapM, boolean remember,
			Long expectedVersion) {
		ImportBatch batch = owned(userId, batchId);
		ConflictException.requireVersion(expectedVersion, batch.getVersion());
		Instant now = clock.instant();
		batch.selectCandidate(lineNo, rank, snapM, now);
		ImportLine line = batch.line(lineNo);
		if (remember) {
			remember(userId, line, AddressMemory.Source.CANDIDATE, now);
		}
		batches.saveAndFlush(batch);
		return view(batch, line, remember);
	}

	@Override
	@Transactional
	public LineLocation pin(UUID userId, UUID batchId, int lineNo, double lat, double lng, String entrance, Double snapM,
			boolean remember, Long expectedVersion) {
		ImportBatch batch = owned(userId, batchId);
		ConflictException.requireVersion(expectedVersion, batch.getVersion());
		Instant now = clock.instant();
		batch.pinManually(lineNo, lat, lng, entrance, snapM, now);
		ImportLine line = batch.line(lineNo);
		if (remember) {
			remember(userId, line, AddressMemory.Source.MANUAL, now);
		}
		batches.saveAndFlush(batch);
		return view(batch, line, remember);
	}

	/** Uma memória ativa por endereço: a nova substitui (e invalida) a anterior. */
	private void remember(UUID userId, ImportLine line, AddressMemory.Source source, Instant now) {
		String key = line.addressKey();
		memories.findByUserIdAndAddressKeyAndInvalidatedAtIsNull(userId, key).ifPresent(old -> {
			old.invalidate(now);
			memories.saveAndFlush(old);
		});
		memories.saveAndFlush(AddressMemory.of(Uuid7.next(now), userId, key,
				line.complementKey(), line.getGeoLat(), line.getGeoLng(), line.getGeoEntrance(),
				source, line.getGeoSnapM(), now));
	}

	private static LineLocation view(ImportBatch batch, ImportLine line, boolean remembered) {
		return new LineLocation(line.getLineNo(), line.getGeoStatus().name(),
				line.getGeoSource() == null ? null : line.getGeoSource().name(), line.getGeoPrecision(),
				line.getGeoSnapM() == null ? null : line.getGeoSnapM().doubleValue(), remembered, batch.getVersion());
	}

	private ImportBatch owned(UUID userId, UUID batchId) {
		return batches.findByIdAndUserId(batchId, userId).orElseThrow(() -> new NotFoundException("Import"));
	}

}
