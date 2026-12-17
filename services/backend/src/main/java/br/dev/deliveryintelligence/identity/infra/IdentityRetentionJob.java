package br.dev.deliveryintelligence.identity.infra;

import br.dev.deliveryintelligence.identity.application.FederatedLoginService;
import br.dev.deliveryintelligence.identity.application.PasswordResetService;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;

/**
 * Retenção diária de dados de autenticação descartáveis: tokens de recuperação vencidos/usados
 * ({@code di.identity.password-reset.retention}) e nonces/ID tokens de login social vencidos há mais de 1 dia.
 */
@Component
class IdentityRetentionJob {

	private static final Logger log = LoggerFactory.getLogger(IdentityRetentionJob.class);

	private final PasswordResetService passwordReset;

	private final FederatedLoginService federated;

	IdentityRetentionJob(PasswordResetService passwordReset, FederatedLoginService federated) {
		this.passwordReset = passwordReset;
		this.federated = federated;
	}

	@Scheduled(cron = "${di.identity.purge-cron:0 45 3 * * *}", zone = "America/Sao_Paulo")
	void purge() {
		log.info("identity.retention_purged passwordReset={} federated={}", passwordReset.purgeExpired(),
				federated.purgeExpired());
	}

}
