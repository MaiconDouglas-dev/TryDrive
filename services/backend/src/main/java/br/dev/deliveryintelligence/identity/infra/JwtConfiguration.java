package br.dev.deliveryintelligence.identity.infra;

import java.security.GeneralSecurityException;
import java.security.KeyFactory;
import java.security.KeyPairGenerator;
import java.security.interfaces.RSAPrivateCrtKey;
import java.security.interfaces.RSAPublicKey;
import java.security.spec.PKCS8EncodedKeySpec;
import java.security.spec.RSAPublicKeySpec;
import java.util.Base64;

import com.nimbusds.jose.jwk.JWKSet;
import com.nimbusds.jose.jwk.RSAKey;
import com.nimbusds.jose.jwk.source.ImmutableJWKSet;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.security.oauth2.core.DelegatingOAuth2TokenValidator;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtEncoder;
import org.springframework.security.oauth2.jwt.JwtValidators;
import org.springframework.security.oauth2.jwt.NimbusJwtDecoder;
import org.springframework.security.oauth2.jwt.NimbusJwtEncoder;

/** Chave RSA de assinatura dos access tokens (RS256) e o decoder usado pelo resource server. */
@Configuration(proxyBeanMethods = false)
class JwtConfiguration {

	private static final Logger log = LoggerFactory.getLogger(JwtConfiguration.class);

	static final int MIN_KEY_BITS = 2048;

	@Bean
	RSAKey jwtSigningKey(IdentityProperties properties) {
		IdentityProperties.Jwt jwt = properties.jwt();
		RSAPrivateCrtKey privateKey;
		if (jwt.privateKeyPem() != null && !jwt.privateKeyPem().isBlank()) {
			privateKey = parsePkcs8(jwt.privateKeyPem());
		}
		else if (jwt.allowEphemeralKey()) {
			log.warn("Nenhuma chave JWT configurada: usando chave efêmera. Tokens perdem validade ao reiniciar. "
					+ "Proibido em produção.");
			privateKey = generate();
		}
		else {
			throw new IllegalStateException("di.identity.jwt.private-key-pem é obrigatório (JWT_PRIVATE_KEY_PEM)");
		}
		if (privateKey.getModulus().bitLength() < MIN_KEY_BITS) {
			throw new IllegalStateException("Chave JWT RSA precisa de pelo menos " + MIN_KEY_BITS + " bits");
		}
		return new RSAKey.Builder(publicKeyOf(privateKey)).privateKey(privateKey).keyID(jwt.keyId()).build();
	}

	@Bean
	JwtEncoder jwtEncoder(RSAKey jwtSigningKey) {
		return new NimbusJwtEncoder(new ImmutableJWKSet<>(new JWKSet(jwtSigningKey)));
	}

	@Bean
	JwtDecoder jwtDecoder(RSAKey jwtSigningKey, IdentityProperties properties, SessionStatusValidator sessions)
			throws Exception {
		NimbusJwtDecoder decoder = NimbusJwtDecoder.withPublicKey(jwtSigningKey.toRSAPublicKey()).build();
		// A sessão é conferida por último: só tokens com assinatura, emissor e validade corretos chegam ao banco.
		decoder.setJwtValidator(new DelegatingOAuth2TokenValidator<>(
				JwtValidators.createDefaultWithIssuer(properties.issuer()), sessions));
		return decoder;
	}

	static RSAPrivateCrtKey parsePkcs8(String pem) {
		String base64 = pem.replace("-----BEGIN PRIVATE KEY-----", "")
			.replace("-----END PRIVATE KEY-----", "")
			.replaceAll("\\s", "");
		try {
			byte[] der = Base64.getDecoder().decode(base64);
			return (RSAPrivateCrtKey) KeyFactory.getInstance("RSA").generatePrivate(new PKCS8EncodedKeySpec(der));
		}
		catch (GeneralSecurityException | IllegalArgumentException | ClassCastException ex) {
			throw new IllegalStateException("Chave JWT inválida: esperado RSA PKCS#8 em PEM", ex);
		}
	}

	private static RSAPublicKey publicKeyOf(RSAPrivateCrtKey privateKey) {
		try {
			return (RSAPublicKey) KeyFactory.getInstance("RSA")
				.generatePublic(new RSAPublicKeySpec(privateKey.getModulus(), privateKey.getPublicExponent()));
		}
		catch (GeneralSecurityException ex) {
			throw new IllegalStateException(ex);
		}
	}

	private static RSAPrivateCrtKey generate() {
		try {
			KeyPairGenerator generator = KeyPairGenerator.getInstance("RSA");
			generator.initialize(MIN_KEY_BITS);
			return (RSAPrivateCrtKey) generator.generateKeyPair().getPrivate();
		}
		catch (GeneralSecurityException ex) {
			throw new IllegalStateException(ex);
		}
	}

}
