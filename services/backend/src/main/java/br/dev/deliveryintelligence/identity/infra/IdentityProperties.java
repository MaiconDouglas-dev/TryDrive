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
		@DefaultValue RateLimit rateLimit) {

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

}
