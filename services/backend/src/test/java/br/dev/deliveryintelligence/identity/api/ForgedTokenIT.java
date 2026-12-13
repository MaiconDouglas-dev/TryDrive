package br.dev.deliveryintelligence.identity.api;

import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.security.KeyPairGenerator;
import java.security.interfaces.RSAPrivateKey;
import java.security.interfaces.RSAPublicKey;
import java.time.Instant;
import java.util.UUID;

import com.nimbusds.jose.jwk.JWKSet;
import com.nimbusds.jose.jwk.RSAKey;
import com.nimbusds.jose.jwk.source.ImmutableJWKSet;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.security.oauth2.jose.jws.SignatureAlgorithm;
import org.springframework.security.oauth2.jwt.JwsHeader;
import org.springframework.security.oauth2.jwt.JwtClaimsSet;
import org.springframework.security.oauth2.jwt.JwtEncoder;
import org.springframework.security.oauth2.jwt.JwtEncoderParameters;
import org.springframework.security.oauth2.jwt.NimbusJwtEncoder;
import org.springframework.test.web.servlet.MockMvc;

import br.dev.deliveryintelligence.TestcontainersConfiguration;

/** Tokens forjados, de outro emissor ou expirados não autenticam. */
@SpringBootTest(properties = "di.identity.rate-limit.requests-per-ip=100000")
@AutoConfigureMockMvc
@Import(TestcontainersConfiguration.class)
class ForgedTokenIT {

	@Autowired
	MockMvc mvc;

	@Autowired
	JwtEncoder realEncoder;

	@Test
	void tokenSignedWithAnotherKeyIsRejected() throws Exception {
		var generator = KeyPairGenerator.getInstance("RSA");
		generator.initialize(2048);
		var pair = generator.generateKeyPair();
		RSAKey attackerKey = new RSAKey.Builder((RSAPublicKey) pair.getPublic())
			.privateKey((RSAPrivateKey) pair.getPrivate()).keyID("dev").build();
		JwtEncoder attacker = new NimbusJwtEncoder(new ImmutableJWKSet<>(new JWKSet(attackerKey)));

		assertRejected(attacker, claims("delivery-intelligence", Instant.now().plusSeconds(600)));
	}

	@Test
	void tokenFromAnotherIssuerIsRejected() throws Exception {
		assertRejected(realEncoder, claims("outro-emissor", Instant.now().plusSeconds(600)));
	}

	@Test
	void expiredTokenIsRejected() throws Exception {
		assertRejected(realEncoder, claims("delivery-intelligence", Instant.now().minusSeconds(3600)));
	}

	private void assertRejected(JwtEncoder encoder, JwtClaimsSet claims) throws Exception {
		String token = encoder
			.encode(JwtEncoderParameters.from(JwsHeader.with(SignatureAlgorithm.RS256).keyId("dev").build(), claims))
			.getTokenValue();
		new AuthApi(mvc).logoutAll(token).andExpect(status().isUnauthorized());
	}

	private static JwtClaimsSet claims(String issuer, Instant expiresAt) {
		return JwtClaimsSet.builder()
			.issuer(issuer)
			.subject(UUID.randomUUID().toString())
			.issuedAt(expiresAt.minusSeconds(900))
			.expiresAt(expiresAt)
			.build();
	}

}
