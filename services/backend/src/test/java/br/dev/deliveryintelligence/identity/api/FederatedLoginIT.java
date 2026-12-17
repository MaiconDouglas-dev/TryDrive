package br.dev.deliveryintelligence.identity.api;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.time.Duration;
import java.time.Instant;
import java.util.Date;
import java.util.Map;
import java.util.UUID;

import br.dev.deliveryintelligence.TestcontainersConfiguration;
import br.dev.deliveryintelligence.identity.domain.ExternalIdentity.Provider;
import br.dev.deliveryintelligence.identity.infra.FederatedProperties;
import br.dev.deliveryintelligence.identity.infra.FederatedTokenVerifier;
import br.dev.deliveryintelligence.identity.infra.TokenHashing;
import com.jayway.jsonpath.JsonPath;
import com.nimbusds.jose.JWSAlgorithm;
import com.nimbusds.jose.JWSHeader;
import com.nimbusds.jose.crypto.RSASSASigner;
import com.nimbusds.jose.jwk.RSAKey;
import com.nimbusds.jose.jwk.gen.RSAKeyGenerator;
import com.nimbusds.jwt.JWTClaimsSet;
import com.nimbusds.jwt.SignedJWT;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;

import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.boot.test.system.CapturedOutput;
import org.springframework.boot.test.system.OutputCaptureExtension;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.context.annotation.Primary;
import org.springframework.http.MediaType;
import org.springframework.security.oauth2.jwt.NimbusJwtDecoder;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;

/**
 * CTO REVIEW 009, M7: login social validado no servidor. Os tokens são assinados por chaves geradas no teste e o
 * verificador de teste só troca a origem das chaves públicas (JWKS) — emissor, audiência, validade, nonce e uso único
 * são as regras de produção. Nenhuma chamada a Google ou Apple.
 */
@SpringBootTest(properties = { "di.identity.rate-limit.requests-per-ip=100000",
		"di.identity.federated.google.audiences=test-google-client",
		"di.identity.federated.apple.audiences=br.test.trydrive" })
@AutoConfigureMockMvc
@Import({ TestcontainersConfiguration.class, FederatedLoginIT.Keys.class })
@ExtendWith(OutputCaptureExtension.class)
class FederatedLoginIT {

	static RSAKey googleKey;

	static RSAKey appleKey;

	static RSAKey attackerKey;

	@BeforeAll
	static void keys() throws Exception {
		googleKey = new RSAKeyGenerator(2048).keyID("g1").generate();
		appleKey = new RSAKeyGenerator(2048).keyID("a1").generate();
		attackerKey = new RSAKeyGenerator(2048).keyID("g1").generate();
	}

	@TestConfiguration(proxyBeanMethods = false)
	static class Keys {

		@Bean
		@Primary
		FederatedTokenVerifier testVerifier(FederatedProperties properties) {
			return new FederatedTokenVerifier(properties) {
				@Override
				protected NimbusJwtDecoder baseDecoder(Provider provider) {
					try {
						var key = provider == Provider.GOOGLE ? googleKey : appleKey;
						return NimbusJwtDecoder.withPublicKey(key.toRSAPublicKey()).build();
					}
					catch (Exception ex) {
						throw new IllegalStateException(ex);
					}
				}
			};
		}

	}

	@Autowired
	MockMvc mvc;

	static String token(RSAKey key, Map<String, Object> claims) throws Exception {
		var builder = new JWTClaimsSet.Builder().issueTime(new Date())
			.expirationTime(Date.from(Instant.now().plus(Duration.ofMinutes(30))))
			.jwtID(UUID.randomUUID().toString());
		claims.forEach((k, v) -> {
			if (v instanceof Instant instant) {
				builder.claim(k, Date.from(instant));
			}
			else {
				builder.claim(k, v);
			}
		});
		var jwt = new SignedJWT(new JWSHeader.Builder(JWSAlgorithm.RS256).keyID(key.getKeyID()).build(),
				builder.build());
		jwt.sign(new RSASSASigner(key));
		return jwt.serialize();
	}

	static String google(String sub, String email, Object... extra) throws Exception {
		var claims = new java.util.HashMap<String, Object>(Map.of("iss", "https://accounts.google.com", "aud",
				"test-google-client", "sub", sub, "email", email, "email_verified", true));
		for (int i = 0; i < extra.length; i += 2) {
			claims.put((String) extra[i], extra[i + 1]);
		}
		return token(googleKey, claims);
	}

	String nonce() throws Exception {
		String body = mvc.perform(post("/api/v1/auth/federated/nonce"))
			.andExpect(status().isCreated())
			.andReturn()
			.getResponse()
			.getContentAsString();
		return JsonPath.read(body, "$.nonce");
	}

	String apple(String sub, String email, String rawNonce) throws Exception {
		return token(appleKey, Map.of("iss", "https://appleid.apple.com", "aud", "br.test.trydrive", "sub", sub,
				"email", email, "email_verified", "true", "is_private_email", "true", "nonce",
				TokenHashing.sha256Hex(rawNonce)));
	}

	ResultActions login(String provider, String idToken, String nonce) throws Exception {
		String body = nonce == null ? "{\"idToken\":\"%s\"}".formatted(idToken)
				: "{\"idToken\":\"%s\",\"nonce\":\"%s\"}".formatted(idToken, nonce);
		return mvc.perform(post("/api/v1/auth/federated/" + provider).contentType(MediaType.APPLICATION_JSON)
			.content(body));
	}

	static String userOf(ResultActions result) throws Exception {
		String access = JsonPath.read(result.andReturn().getResponse().getContentAsString(), "$.accessToken");
		String payload = new String(java.util.Base64.getUrlDecoder().decode(access.split("\\.")[1]));
		return JsonPath.read(payload, "$.sub");
	}

	@Test
	void googleCreatesAccountOnceAndFindsItBySubject(CapturedOutput output) throws Exception {
		String first = google("g-sub-1", "social@example.com");
		var created = login("google", first, null).andExpect(status().isOk());
		var again = login("google", google("g-sub-1", "outro-email@example.com"), null).andExpect(status().isOk());

		assertThat(userOf(again)).isEqualTo(userOf(created)); // mesma conta pelo sub, mesmo com e-mail diferente
		assertThat(output.getAll()).doesNotContain(first).doesNotContain("social@example.com");
	}

	@Test
	void sameIdTokenCannotBeUsedTwice() throws Exception {
		String idToken = google("g-sub-replay", "replay@example.com");
		login("google", idToken, null).andExpect(status().isOk());
		login("google", idToken, null).andExpect(status().isUnauthorized())
			.andExpect(jsonPath("$.code").value("FEDERATED_TOKEN_INVALID"));
	}

	@Test
	void rejectsWrongAudienceIssuerExpiryAndSignature() throws Exception {
		login("google", google("g-x", "x1@example.com", "aud", "outro-app"), null)
			.andExpect(jsonPath("$.code").value("FEDERATED_TOKEN_INVALID"));
		login("google", google("g-x", "x2@example.com", "iss", "https://evil.example"), null)
			.andExpect(jsonPath("$.code").value("FEDERATED_TOKEN_INVALID"));
		login("google", google("g-x", "x3@example.com", "exp", Instant.now().minus(Duration.ofMinutes(5))), null)
			.andExpect(jsonPath("$.code").value("FEDERATED_TOKEN_INVALID"));
		String forged = token(attackerKey, Map.of("iss", "https://accounts.google.com", "aud", "test-google-client",
				"sub", "g-x", "email", "x4@example.com", "email_verified", true));
		login("google", forged, null).andExpect(status().isUnauthorized());
		login("google", "nao-e-um-jwt", null).andExpect(status().isUnauthorized());
	}

	@Test
	void existingEmailIsNotLinkedAutomatically() throws Exception {
		var api = new AuthApi(mvc);
		api.register("dono@example.com", "rota-segura-2026").andExpect(status().isCreated());

		login("google", google("g-intruso", "dono@example.com"), null).andExpect(status().isConflict())
			.andExpect(jsonPath("$.code").value("FEDERATED_ACCOUNT_EXISTS"));
		api.login("dono@example.com", "rota-segura-2026").andExpect(status().isOk());
	}

	@Test
	void unverifiedEmailCannotCreateAccount() throws Exception {
		login("google", google("g-unverified", "nao-verificado@example.com", "email_verified", false), null)
			.andExpect(status().isBadRequest())
			.andExpect(jsonPath("$.code").value("FEDERATED_EMAIL_REQUIRED"));
	}

	@Test
	void socialOnlyAccountCannotLoginWithPassword() throws Exception {
		login("google", google("g-sem-senha", "sem-senha@example.com"), null).andExpect(status().isOk());
		new AuthApi(mvc).login("sem-senha@example.com", "qualquer-senha-2026")
			.andExpect(status().isUnauthorized())
			.andExpect(jsonPath("$.code").value("INVALID_CREDENTIALS"));
	}

	@Test
	void appleRequiresServerNonceUsedOnce() throws Exception {
		String n1 = nonce();
		login("apple", apple("a-sub-1", "abc@privaterelay.appleid.com", n1), null).andExpect(status().isUnauthorized());
		login("apple", apple("a-sub-1", "abc@privaterelay.appleid.com", n1), "outro-nonce")
			.andExpect(status().isUnauthorized());
		login("apple", apple("a-sub-1", "abc@privaterelay.appleid.com", n1), n1).andExpect(status().isOk());
		// nonce já consumido não serve para outro token
		login("apple", apple("a-sub-1", "abc@privaterelay.appleid.com", n1), n1).andExpect(status().isUnauthorized());
		// nonce inventado pelo app (não emitido pelo servidor) também não
		login("apple", apple("a-sub-1", "abc@privaterelay.appleid.com", "inventado"), "inventado")
			.andExpect(status().isUnauthorized());
		String n2 = nonce();
		login("apple", apple("a-sub-1", "abc@privaterelay.appleid.com", n2), n2).andExpect(status().isOk());
	}

}
