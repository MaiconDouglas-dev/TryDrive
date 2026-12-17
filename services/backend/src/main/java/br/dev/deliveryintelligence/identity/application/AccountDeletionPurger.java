package br.dev.deliveryintelligence.identity.application;

import java.util.UUID;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;

import br.dev.deliveryintelligence.identity.domain.AccountDeletion;

/**
 * Conclui as exclusões de conta: logo após o pedido (quando não há carência) e, de tempos em tempos, as pendentes —
 * inclusive as que falharam. Cada conta é removida na sua própria transação ({@link AccountLifecycleService#purge}).
 */
@Component
public class AccountDeletionPurger {

	private static final Logger log = LoggerFactory.getLogger(AccountDeletionPurger.class);

	private final AccountLifecycleService lifecycle;

	AccountDeletionPurger(AccountLifecycleService lifecycle) {
		this.lifecycle = lifecycle;
	}

	/** Remove agora se o prazo já venceu. Falha não desfaz o pedido: fica PENDING e o job tenta de novo. */
	public AccountDeletion purgeIfDue(AccountDeletion requested) {
		try {
			return lifecycle.purge(requested.getUserId());
		}
		catch (RuntimeException ex) {
			log.warn("identity.account_deletion_purge_failed userId={} error={}", requested.getUserId(),
					ex.getClass().getSimpleName());
			return requested;
		}
	}

	@Scheduled(fixedDelayString = "${di.identity.account-deletion.purge-interval:5m}")
	public void purgeDue() {
		for (UUID userId : lifecycle.dueDeletions()) {
			try {
				lifecycle.purge(userId);
			}
			catch (RuntimeException ex) {
				log.warn("identity.account_deletion_purge_failed userId={} error={}", userId,
						ex.getClass().getSimpleName());
			}
		}
	}

}
