package br.dev.deliveryintelligence.identity.infra;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.security.KeyPairGenerator;
import java.util.Base64;

import org.junit.jupiter.api.Test;

class JwtConfigurationTest {

	@Test
	void parsesPkcs8PemAndDerivesPublicKey() throws Exception {
		var generator = KeyPairGenerator.getInstance("RSA");
		generator.initialize(2048);
		var pair = generator.generateKeyPair();
		String pem = "-----BEGIN PRIVATE KEY-----\n"
				+ Base64.getMimeEncoder(64, "\n".getBytes()).encodeToString(pair.getPrivate().getEncoded())
				+ "\n-----END PRIVATE KEY-----\n";

		var key = new JwtConfiguration().jwtSigningKey(props(pem, false));

		assertThat(key.toRSAPublicKey()).isEqualTo(pair.getPublic());
		assertThat(key.getKeyID()).isEqualTo("k1");
	}

	@Test
	void failsWithoutKeyWhenEphemeralNotAllowed() {
		assertThatThrownBy(() -> new JwtConfiguration().jwtSigningKey(props(null, false)))
			.isInstanceOf(IllegalStateException.class);
	}

	@Test
	void rejectsKeysSmallerThan2048Bits() throws Exception {
		var generator = KeyPairGenerator.getInstance("RSA");
		generator.initialize(1024);
		String pem = Base64.getEncoder().encodeToString(generator.generateKeyPair().getPrivate().getEncoded());
		assertThatThrownBy(() -> new JwtConfiguration().jwtSigningKey(props(pem, false)))
			.isInstanceOf(IllegalStateException.class)
			.hasMessageContaining("2048");
	}

	@Test
	void rejectsGarbage() {
		assertThatThrownBy(() -> new JwtConfiguration().jwtSigningKey(props("not-a-key", false)))
			.isInstanceOf(IllegalStateException.class);
	}

	private static IdentityProperties props(String pem, boolean ephemeral) {
		return new IdentityProperties("test", java.time.Duration.ofMinutes(15), java.time.Duration.ofDays(30),
				new IdentityProperties.Jwt(pem, "k1", ephemeral),
				new IdentityProperties.RateLimit(30, java.time.Duration.ofMinutes(1), 5, java.time.Duration.ofMinutes(15), 100_000), null,
				java.time.Duration.ofMinutes(5), null);
	}

}
