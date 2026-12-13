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
 */
@ConfigurationProperties("di.imports")
public record ImportProperties(@DefaultValue("20") int maxOpenBatchesPerUser, @DefaultValue Retention retention) {

	/**
	 * @param uncommitted lote nunca usado em rota é apagado depois disto
	 * @param committed lote já usado é apagado depois disto (as paradas guardam a própria cópia do endereço; perde-se
	 * só o texto colado e a revisão)
	 */
	public record Retention(@DefaultValue("false") boolean enabled, @DefaultValue("7d") Duration uncommitted,
			@DefaultValue("30d") Duration committed, @DefaultValue("0 30 3 * * *") String cron) {
	}

}
