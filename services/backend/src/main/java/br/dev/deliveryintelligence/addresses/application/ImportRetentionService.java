package br.dev.deliveryintelligence.addresses.application;

import java.time.Clock;
import java.time.Instant;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import br.dev.deliveryintelligence.addresses.infra.ImportBatchRepository;
import br.dev.deliveryintelligence.addresses.infra.ImportProperties;

/**
 * Expurgo de lotes vencidos. Linhas vão junto (FK em cascata); encomendas criadas a partir do lote perdem só a
 * referência de origem ({@code import_batch_id} vira nulo). Log apenas com contagens.
 */
@Service
public class ImportRetentionService {

	private static final Logger log = LoggerFactory.getLogger(ImportRetentionService.class);

	private final ImportBatchRepository batches;

	private final ImportProperties properties;

	private final Clock clock;

	ImportRetentionService(ImportBatchRepository batches, ImportProperties properties, Clock clock) {
		this.batches = batches;
		this.properties = properties;
		this.clock = clock;
	}

	public record PurgeResult(int uncommitted, int committed) {
	}

	@Transactional
	public PurgeResult purgeExpired() {
		Instant now = clock.instant();
		int open = batches.deleteUncommittedCreatedBefore(now.minus(properties.retention().uncommitted()));
		int used = batches.deleteCommittedBefore(now.minus(properties.retention().committed()));
		log.info("addresses.import_retention_purge uncommitted={} committed={}", open, used);
		return new PurgeResult(open, used);
	}

}
