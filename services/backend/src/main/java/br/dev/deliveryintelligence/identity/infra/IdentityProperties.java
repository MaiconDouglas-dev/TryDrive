package br.dev.deliveryintelligence.identity.infra;

import java.time.Duration;

import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;

/** Parâmetros de identidade (prefixo {@code di.identity}). Ver application.yml e docs/adr/0007. */
@ConfigurationProperties("di.identity")
public record IdentityProperties(
		@DefaultValue("delivery-intelligence") String issuer,
		@DefaultValue("15m") Duration accessTokenTtl,
		@DefaultValue("30d") Duration refreshTokenTtl,
		@DefaultValue Jwt jwt,
		@DefaultValue RateLimit rateLimit,
		@DefaultValue PasswordReset passwordReset,
		@DefaultValue("5m") Duration recentAuthWindow,
		@DefaultValue AccountDeletion accountDeletion) {

	/**
	 * @param privateKeyPem chave RSA privada PKCS#8 em PEM (obrigatória em produção, via variável de ambiente)
	 * @param keyId identificador da chave no cabeçalho {@code kid}, para rotação futura
	 * @param allowEphemeralKey gera uma chave temporária na inicialização quando nenhuma for informada (apenas dev/test)
	 */
	public record Jwt(String privateKeyPem, @DefaultValue("dev") String keyId,
			@DefaultValue("false") boolean allowEphemeralKey) {
	}

	/**
	 * Limites em memória (instância única). Com mais de uma instância, migrar para armazenamento compartilhado.
	 */
	public record RateLimit(
			@DefaultValue("30") int requestsPerIp,
			@DefaultValue("1m") Duration ipWindow,
			@DefaultValue("5") int loginFailuresPerAccount,
			@DefaultValue("15m") Duration loginFailureWindow,
			/** Teto de chaves em memória por limitador (proteção contra esgotamento de memória). */
			@DefaultValue("100000") int maxTrackedKeys) {
	}

	/**
	 * Recuperação de senha (CTO REVIEW 009, M6).
	 * @param tokenTtl validade do link (curta: o link circula por e-mail)
	 * @param requestsPerAccount pedidos por conta na janela; acima disso a resposta continua 202, sem enviar e-mail
	 * @param linkBase início do link no e-mail; o token vai no parâmetro {@code token}
	 * @param mailAdapter {@code dev-outbox} grava o e-mail em {@code devOutboxDir} (somente dev/test); {@code none}
	 * desliga o envio e a recuperação responde 503
	 * @param retention por quanto tempo tokens vencidos ou usados ficam no banco antes de serem apagados
	 */
	public record PasswordReset(
			@DefaultValue("30m") Duration tokenTtl,
			@DefaultValue("3") int requestsPerAccount,
			@DefaultValue("1h") Duration requestWindow,
			@DefaultValue("deliveryintelligence://reset-password") String linkBase,
			@DefaultValue("none") String mailAdapter,
			@DefaultValue("target/dev-mail") String devOutboxDir,
			@DefaultValue("1d") Duration retention) {
	}

	/**
	 * @param grace espera entre o pedido e a remoção dos dados (conta já bloqueada). 0 = remove logo após o pedido.
	 * O prazo de produção é decisão do PO/jurídico (docs/security/PRIVACY_BY_DESIGN.md).
	 * @param purgeInterval intervalo do job que conclui remoções pendentes (inclusive as que falharam)
	 */
	public record AccountDeletion(@DefaultValue("0s") Duration grace, @DefaultValue("5m") Duration purgeInterval) {
	}

}
