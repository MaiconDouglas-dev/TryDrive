package br.dev.deliveryintelligence.addresses.application;

import java.time.Clock;
import java.time.Instant;
import java.util.UUID;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import br.dev.deliveryintelligence.addresses.domain.ImportBatch;
import br.dev.deliveryintelligence.addresses.domain.LineResolution;
import br.dev.deliveryintelligence.addresses.domain.ParsedAddress;
import br.dev.deliveryintelligence.addresses.infra.ImportBatchRepository;
import br.dev.deliveryintelligence.addresses.infra.ImportProperties;
import br.dev.deliveryintelligence.platform.ConflictException;
import br.dev.deliveryintelligence.platform.NotFoundException;
import br.dev.deliveryintelligence.platform.Uuid7;

/** Importação por colagem. Nunca registra em log o texto ou os campos (endereços de terceiros). */
@Service
public class ImportService {

	public static final String IMPORT_LIMIT_REACHED = "IMPORT_LIMIT_REACHED";

	private final ImportBatchRepository batches;

	private final ImportProperties properties;

	private final Clock clock;

	ImportService(ImportBatchRepository batches, ImportProperties properties, Clock clock) {
		this.batches = batches;
		this.properties = properties;
		this.clock = clock;
	}

	@Transactional
	public ImportBatch importPastedText(UUID userId, String text) {
		if (batches.countByUserIdAndCommittedRouteIdIsNull(userId) >= properties.maxOpenBatchesPerUser()) {
			throw new ConflictException(IMPORT_LIMIT_REACHED);
		}
		Instant now = clock.instant();
		ImportBatch batch = ImportBatch.fromPastedText(Uuid7.next(now), userId, text, now, () -> Uuid7.next(now));
		return batches.saveAndFlush(batch);
	}

	@Transactional(readOnly = true)
	public ImportBatch get(UUID userId, UUID batchId) {
		return owned(userId, batchId);
	}

	@Transactional
	public ImportBatch resolveLine(UUID userId, UUID batchId, int lineNo, LineResolution resolution,
			ParsedAddress fixed, Boolean standalone, Long expectedVersion) {
		return resolveLine(userId, batchId, lineNo, resolution, fixed, standalone, null, expectedVersion);
	}

	@Transactional
	public ImportBatch resolveLine(UUID userId, UUID batchId, int lineNo, LineResolution resolution,
			ParsedAddress fixed, Boolean standalone, Boolean confirmGroup, Long expectedVersion) {
		return resolveLine(userId, batchId, lineNo, resolution, fixed, null, standalone, confirmGroup,
				expectedVersion);
	}

	/** {@code text}: correção como texto livre, lida pelo mesmo leitor da colagem (só com FIXED). */
	@Transactional
	public ImportBatch resolveLine(UUID userId, UUID batchId, int lineNo, LineResolution resolution,
			ParsedAddress fixed, String text, Boolean standalone, Boolean confirmGroup, Long expectedVersion) {
		ImportBatch batch = owned(userId, batchId);
		ConflictException.requireVersion(expectedVersion, batch.getVersion());
		batch.resolveLine(lineNo, resolution, fixed, text, standalone, confirmGroup, clock.instant());
		return batches.saveAndFlush(batch);
	}

	public ImportProperties.Location locationSettings() {
		return properties.location();
	}

	private ImportBatch owned(UUID userId, UUID batchId) {
		return batches.findByIdAndUserId(batchId, userId).orElseThrow(() -> new NotFoundException("Import"));
	}

}
