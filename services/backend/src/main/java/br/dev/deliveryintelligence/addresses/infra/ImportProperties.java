package br.dev.deliveryintelligence.addresses.infra;

import java.time.Duration;

import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;

/**
 * Limites e retenção dos lotes de importação (CTO REVIEW 002, item 6). Lotes contêm endereços de destinatários
 * (dado pessoal). Os prazos são PROPOSTA técnica — a política definitiva depende de aprovação do PO e parecer jurídico
 * (docs/security/LGPD_REQUIREMENTS.md). Por isso o expurgo vem DESLIGADO por padrão.
 *
 * @param maxOpenBatchesPerUser lotes ainda não usados em rota, por usuário (anti-abuso de armazenamento)
 * @param recoveryLockWait espera máxima pela trava do lote na recuperação da confirmação (ADR-0011)
 */
@ConfigurationProperties("di.imports")
public record ImportProperties(@DefaultValue("20") int maxOpenBatchesPerUser, @DefaultValue Retention retention,
		@DefaultValue Location location, @DefaultValue("1s") Duration recoveryLockWait) {

	public ImportProperties {
		// 0 no PostgreSQL significa esperar para sempre.
		if (recoveryLockWait.toMillis() < 1) {
			throw new IllegalArgumentException("di.imports.recovery-lock-wait precisa ser de pelo menos 1 ms");
		}
	}

	/**
	 * Resolução geográfica antes de virar parada (CTO REVIEW 005).
	 * @param required todas as linhas precisam de ponto (geocodificado, escolhido ou manual) para o commit
	 * @param groupRadiusMeters distância máxima entre pontos para a geografia confirmar um agrupamento (hipótese)
	 * @param groupMinConfidence confiança mínima do geocodificador para confirmar agrupamento automaticamente
	 */
	public record Location(@DefaultValue("true") boolean required, @DefaultValue("30") double groupRadiusMeters,
			@DefaultValue("0.70") double groupMinConfidence) {

		public br.dev.deliveryintelligence.addresses.domain.ImportBatch.GroupRules rules() {
			return new br.dev.deliveryintelligence.addresses.domain.ImportBatch.GroupRules(groupRadiusMeters,
					groupMinConfidence);
		}
	}

	/**
	 * @param uncommitted lote nunca usado em rota é apagado depois disto
	 * @param committed lote já usado é apagado depois disto (as paradas guardam a própria cópia do endereço; perde-se
	 * só o texto colado e a revisão)
	 */
	public record Retention(@DefaultValue("false") boolean enabled, @DefaultValue("7d") Duration uncommitted,
			@DefaultValue("30d") Duration committed, @DefaultValue("0 30 3 * * *") String cron) {
	}

}
