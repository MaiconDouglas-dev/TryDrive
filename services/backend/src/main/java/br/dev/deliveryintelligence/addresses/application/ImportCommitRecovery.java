package br.dev.deliveryintelligence.addresses.application;

import java.sql.SQLException;
import java.time.Clock;
import java.util.UUID;
import java.util.concurrent.atomic.AtomicBoolean;

import org.springframework.dao.DataAccessException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;

import br.dev.deliveryintelligence.addresses.ImportCommits.CommitIntent;
import br.dev.deliveryintelligence.addresses.domain.ImportBatch;
import br.dev.deliveryintelligence.addresses.domain.ImportBatch.CommitAttribution;
import br.dev.deliveryintelligence.addresses.infra.ImportBatchRepository;
import br.dev.deliveryintelligence.addresses.infra.ImportProperties;
import br.dev.deliveryintelligence.platform.ConflictException;
import br.dev.deliveryintelligence.platform.NotFoundException;

/**
 * Decide uma confirmação sem resposta (ADR-0011): com o lote travado, ou ele já está numa rota, ou a versão revisada é
 * encerrada e nenhuma confirmação dela pode mais gravar. Só devolve depois do COMMIT.
 */
@Service
public class ImportCommitRecovery {

	/** {@code lock_not_available}. */
	private static final String LOCK_NOT_AVAILABLE = "55P03";

	private final ImportBatchRepository batches;

	private final ImportProperties properties;

	private final Clock clock;

	private final TransactionTemplate tx;

	ImportCommitRecovery(ImportBatchRepository batches, ImportProperties properties, Clock clock,
			PlatformTransactionManager transactions) {
		this.batches = batches;
		this.properties = properties;
		this.clock = clock;
		this.tx = new TransactionTemplate(transactions);
		this.tx.setName("ImportCommitRecovery.recover");
	}

	public enum Outcome {

		/** O lote está numa rota. */
		COMMITTED,
		/** Não está, e nenhuma confirmação da versão informada poderá mais ligá-lo. */
		NOT_APPLIED

	}

	/** {@code attribution} só existe com {@link Outcome#COMMITTED}. */
	public record Recovery(Outcome outcome, CommitAttribution attribution, ImportBatch batch) {
	}

	/** A trava não veio no limite: não se sabe o resultado. Nada mudou. */
	public static class CommitStatusUnknownException extends RuntimeException {

		CommitStatusUnknownException() {
			super("COMMIT_STATUS_UNKNOWN");
		}

	}

	public Recovery recover(UUID userId, UUID batchId, CommitIntent intent) {
		AtomicBoolean locked = new AtomicBoolean();
		try {
			return tx.execute(status -> {
				batches.limitLockWait(properties.recoveryLockWait().toMillis() + "ms");
				ImportBatch batch = batches.lockByIdAndUserId(batchId, userId)
					.orElseThrow(() -> new NotFoundException("Import"));
				locked.set(true);
				return decide(batch, userId, intent);
			});
		}
		catch (DataAccessException ex) {
			if (!locked.get() && isLockTimeout(ex)) {
				throw new CommitStatusUnknownException();
			}
			throw ex;
		}
	}

	private Recovery decide(ImportBatch batch, UUID userId, CommitIntent intent) {
		if (batch.getCommittedRouteId() != null) {
			CommitAttribution attribution = batch.attributionOf(intent);
			batch.getLines().size(); // a resposta é montada fora da transação
			return new Recovery(Outcome.COMMITTED, attribution, batch);
		}
		if (intent.reviewedVersion() > batch.getVersion()) {
			throw new ConflictException(ConflictException.VERSION_CONFLICT);
		}
		if (intent.reviewedVersion() == batch.getVersion()
				&& batches.supersede(batch.getId(), userId, intent.reviewedVersion(), clock.instant()) != 1) {
			throw new IllegalStateException("lote travado mudou de estado");
		}
		ImportBatch current = batches.findByIdAndUserId(batch.getId(), userId).orElseThrow();
		return new Recovery(Outcome.NOT_APPLIED, null, current);
	}

	private static boolean isLockTimeout(Throwable ex) {
		for (Throwable cause = ex; cause != null; cause = cause.getCause()) {
			if (cause instanceof SQLException sql && LOCK_NOT_AVAILABLE.equals(sql.getSQLState())) {
				return true;
			}
		}
		return false;
	}

}
