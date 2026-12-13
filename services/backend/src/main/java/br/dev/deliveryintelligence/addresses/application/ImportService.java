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
import br.dev.deliveryintelligence.platform.ConflictException;
import br.dev.deliveryintelligence.platform.NotFoundException;
import br.dev.deliveryintelligence.platform.Uuid7;

/** Importação por colagem. Nunca registra em log o texto ou os campos (endereços de terceiros). */
@Service
public class ImportService {

	private final ImportBatchRepository batches;

	private final Clock clock;

	ImportService(ImportBatchRepository batches, Clock clock) {
		this.batches = batches;
		this.clock = clock;
	}

	@Transactional
	public ImportBatch importPastedText(UUID userId, String text) {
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
			ParsedAddress fixed, Long expectedVersion) {
		ImportBatch batch = owned(userId, batchId);
		ConflictException.requireVersion(expectedVersion, batch.getVersion());
		batch.resolveLine(lineNo, resolution, fixed, clock.instant());
		return batches.saveAndFlush(batch);
	}

	private ImportBatch owned(UUID userId, UUID batchId) {
		return batches.findByIdAndUserId(batchId, userId).orElseThrow(() -> new NotFoundException("Import"));
	}

}
