package br.dev.deliveryintelligence.addresses.infra;

import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.context.annotation.Configuration;
import org.springframework.scheduling.annotation.EnableScheduling;
import org.springframework.scheduling.annotation.Scheduled;

import br.dev.deliveryintelligence.addresses.application.ImportRetentionService;

/** Agenda o expurgo só quando {@code di.imports.retention.enabled=true} (desligado até a política ser aprovada). */
@Configuration(proxyBeanMethods = false)
@EnableScheduling
@ConditionalOnProperty(name = "di.imports.retention.enabled", havingValue = "true")
class ImportRetentionJob {

	private final ImportRetentionService retention;

	ImportRetentionJob(ImportRetentionService retention) {
		this.retention = retention;
	}

	@Scheduled(cron = "${di.imports.retention.cron:0 30 3 * * *}", zone = "America/Sao_Paulo")
	void purge() {
		retention.purgeExpired();
	}

}
