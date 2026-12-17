package br.dev.deliveryintelligence.identity.infra;

import br.dev.deliveryintelligence.identity.application.PasswordResetService;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;

/** Apaga tokens de recuperação vencidos ou usados após {@code di.identity.password-reset.retention}. */
@Component
class PasswordResetRetentionJob {

	private static final Logger log = LoggerFactory.getLogger(PasswordResetRetentionJob.class);

	private final PasswordResetService service;

	PasswordResetRetentionJob(PasswordResetService service) {
		this.service = service;
	}

	@Scheduled(cron = "${di.identity.password-reset.purge-cron:0 45 3 * * *}", zone = "America/Sao_Paulo")
	void purge() {
		log.info("identity.password_reset_purged count={}", service.purgeExpired());
	}

}
