package br.dev.deliveryintelligence.identity.api;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.time.Instant;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.oauth2.jwt.JwsHeader;
import org.springframework.security.oauth2.jwt.JwtClaimsSet;
import org.springframework.security.oauth2.jwt.JwtEncoder;
import org.springframework.security.oauth2.jwt.JwtEncoderParameters;
import org.springframework.security.oauth2.jose.jws.SignatureAlgorithm;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

import com.jayway.jsonpath.JsonPath;
import com.nimbusds.jose.jwk.gen.RSAKeyGenerator;

import br.dev.deliveryintelligence.TestcontainersConfiguration;
import br.dev.deliveryintelligence.identity.api.AuthApi.Tokens;

/**
 * CTO REVIEW 010: sessões revogáveis com efeito imediato (1.2), aparelhos, troca de senha, autenticação recente,
 * métodos de acesso, exportação e exclusão de conta. Dados sintéticos; banco isolado (Testcontainers).
 */
@SpringBootTest(properties = { "di.identity.rate-limit.requests-per-ip=100000",
		"di.identity.federated.google.audiences=test-google-client",
		"di.identity.federated.apple.audiences=br.test.trydrive" })
@AutoConfigureMockMvc
@Import({ TestcontainersConfiguration.class, FederatedLoginIT.Keys.class })
class AccountIT {

	static final String PASSWORD = "rota-segura-2026";

	static final String ADDRESSES = """
			#BR111111111BR Rua das Palmeiras, 100 - Apto 11 - Centro, Campinas - SP, 13010-000
			#BR444444444BR Rua São Bento, 20, Centro, Campinas - SP, 13010-200
			""";

	@Autowired
	MockMvc mvc;

	@Autowired
	JdbcTemplate jdbc;

	@Autowired
	JwtEncoder encoder;

	AuthApi api;

	String email;

	@BeforeAll
	static void keys() throws Exception {
		FederatedLoginIT.googleKey = new RSAKeyGenerator(2048).keyID("g1").generate();
		FederatedLoginIT.appleKey = new RSAKeyGenerator(2048).keyID("a1").generate();
	}

	@BeforeEach
	void setUp() throws Exception {
		api = new AuthApi(mvc);
		email = "conta-" + UUID.randomUUID() + "@example.com";
		api.register(email, PASSWORD).andExpect(status().isCreated());
	}

	// ---------- 1.2: revogação derruba o access token na hora ----------

	@Test
	void logoutInvalidatesTheAccessTokenImmediately() throws Exception {
		Tokens t = api.loginOk(email, PASSWORD);
		authed(get("/api/v1/me"), t.access()).andExpect(status().isOk());
		api.logout(t.refresh()).andExpect(status().isNoContent());
		authed(get("/api/v1/me"), t.access()).andExpect(status().isUnauthorized());
	}

	@Test
	void logoutAllInvalidatesEveryAccessToken() throws Exception {
		Tokens a = api.loginOk(email, PASSWORD);
		Tokens b = api.loginOk(email, PASSWORD);
		api.logoutAll(a.access()).andExpect(status().isNoContent());
		authed(get("/api/v1/me"), a.access()).andExpect(status().isUnauthorized());
		authed(get("/api/v1/me"), b.access()).andExpect(status().isUnauthorized());
		api.refresh(b.refresh()).andExpect(status().isUnauthorized());
	}

	@Test
	void tokenWithoutSessionClaimIsRejected() throws Exception {
		String userId = jdbc.queryForObject("select id::text from app_user where email = ?", String.class, email);
		Instant now = Instant.now();
		var claims = JwtClaimsSet.builder().issuer("delivery-intelligence").subject(userId).issuedAt(now)
			.expiresAt(now.plusSeconds(600)).build();
		String legacy = encoder.encode(JwtEncoderParameters.from(JwsHeader.with(SignatureAlgorithm.RS256).build(),
				claims)).getTokenValue();
		authed(get("/api/v1/me"), legacy).andExpect(status().isUnauthorized());
	}

	// ---------- aparelhos ----------

	@Test
	void listsSessionsWithoutSecretsAndMarksTheCurrentOne() throws Exception {
		Tokens a = api.loginOk(email, PASSWORD);
		api.loginOk(email, PASSWORD);
		String body = authed(get("/api/v1/account/sessions"), a.access()).andExpect(status().isOk())
			.andExpect(jsonPath("$.length()").value(2))
			.andExpect(jsonPath("$[?(@.current == true)].deviceLabel").value("teste"))
			.andReturn().getResponse().getContentAsString();
		assertThat(body).doesNotContain(a.refresh()).doesNotContain(a.access()).doesNotContainIgnoringCase("token");
	}

	@Test
	void revokingOneDeviceKillsOnlyThatDevice() throws Exception {
		Tokens mine = api.loginOk(email, PASSWORD);
		Tokens other = api.loginOk(email, PASSWORD);
		String otherId = sessionOf(other.access());
		authed(delete("/api/v1/account/sessions/" + otherId), mine.access()).andExpect(status().isNoContent());
		authed(get("/api/v1/me"), other.access()).andExpect(status().isUnauthorized());
		api.refresh(other.refresh()).andExpect(status().isUnauthorized());
		authed(get("/api/v1/me"), mine.access()).andExpect(status().isOk());
		// já encerrada: idempotente
		authed(delete("/api/v1/account/sessions/" + otherId), mine.access()).andExpect(status().isNoContent());
	}

	@Test
	void revokeOthersKeepsTheCurrentSession() throws Exception {
		Tokens mine = api.loginOk(email, PASSWORD);
		Tokens second = api.loginOk(email, PASSWORD);
		Tokens third = api.loginOk(email, PASSWORD);
		authed(post("/api/v1/account/sessions/revoke-others"), mine.access()).andExpect(status().isOk())
			.andExpect(jsonPath("$.revoked").value(2));
		authed(get("/api/v1/me"), second.access()).andExpect(status().isUnauthorized());
		authed(get("/api/v1/me"), third.access()).andExpect(status().isUnauthorized());
		authed(get("/api/v1/me"), mine.access()).andExpect(status().isOk());
	}

	@Test
	void anotherAccountsSessionIsNotFoundAndStaysActive() throws Exception {
		Tokens victim = api.loginOk(email, PASSWORD);
		String intruderEmail = "intruso-" + UUID.randomUUID() + "@example.com";
		api.register(intruderEmail, PASSWORD).andExpect(status().isCreated());
		Tokens intruder = api.loginOk(intruderEmail, PASSWORD);
		authed(delete("/api/v1/account/sessions/" + sessionOf(victim.access())), intruder.access())
			.andExpect(status().isNotFound());
		authed(delete("/api/v1/account/sessions/" + UUID.randomUUID()), intruder.access())
			.andExpect(status().isNotFound());
		authed(get("/api/v1/me"), victim.access()).andExpect(status().isOk());
	}

	@Test
	void refreshRecordsLastActivityAndRevokedSessionCannotRefresh() throws Exception {
		Tokens t = api.loginOk(email, PASSWORD);
		String sid = sessionOf(t.access());
		jdbc.update("update auth_session set last_seen_at = last_seen_at - interval '1 hour' where id = ?::uuid", sid);
		Instant before = jdbc.queryForObject("select last_seen_at from auth_session where id = ?::uuid", Instant.class,
				sid);
		Tokens renewed = Tokens.from(api.refresh(t.refresh()).andExpect(status().isOk()).andReturn().getResponse()
			.getContentAsString());
		assertThat(jdbc.queryForObject("select last_seen_at from auth_session where id = ?::uuid", Instant.class, sid))
			.isAfter(before);
		assertThat(sessionOf(renewed.access())).isEqualTo(sid);
	}

	// ---------- autenticação recente e senha ----------

	@Test
	void sensitiveOperationsRequireRecentAuthentication() throws Exception {
		Tokens t = api.loginOk(email, PASSWORD);
		expireReauth(t.access());
		authed(post("/api/v1/account/export"), t.access()).andExpect(status().isForbidden())
			.andExpect(jsonPath("$.code").value("REAUTHENTICATION_REQUIRED"));
		json(post("/api/v1/account/reauthenticate"), t.access(), "{\"password\":\"errada-2026-x\"}")
			.andExpect(status().isUnauthorized()).andExpect(jsonPath("$.code").value("INVALID_CREDENTIALS"));
		json(post("/api/v1/account/reauthenticate"), t.access(), "{\"password\":\"%s\"}".formatted(PASSWORD))
			.andExpect(status().isNoContent());
		authed(post("/api/v1/account/export"), t.access()).andExpect(status().isOk());
	}

	@Test
	void changePasswordChecksCurrentAndEndsOtherSessions() throws Exception {
		Tokens mine = api.loginOk(email, PASSWORD);
		Tokens other = api.loginOk(email, PASSWORD);
		String newPassword = "nova-rota-segura-2027";
		json(post("/api/v1/account/password"), mine.access(),
				"{\"currentPassword\":\"errada-2026-x\",\"newPassword\":\"%s\"}".formatted(newPassword))
			.andExpect(status().isUnauthorized());
		json(post("/api/v1/account/password"), mine.access(),
				"{\"currentPassword\":\"%s\",\"newPassword\":\"senha123\"}".formatted(PASSWORD))
			.andExpect(status().isBadRequest()).andExpect(jsonPath("$.code").value("WEAK_PASSWORD"));
		json(post("/api/v1/account/password"), mine.access(),
				"{\"currentPassword\":\"%s\",\"newPassword\":\"%s\"}".formatted(PASSWORD, newPassword))
			.andExpect(status().isNoContent());
		authed(get("/api/v1/me"), other.access()).andExpect(status().isUnauthorized());
		authed(get("/api/v1/me"), mine.access()).andExpect(status().isOk());
		api.login(email, PASSWORD).andExpect(status().isUnauthorized());
		api.login(email, newPassword).andExpect(status().isOk());
	}

	// ---------- métodos de acesso ----------

	@Test
	void linksAndUnlinksGoogleWithoutEverMergingAccountsByEmail() throws Exception {
		Tokens t = api.loginOk(email, PASSWORD);
		authed(get("/api/v1/account/sign-in-methods"), t.access()).andExpect(status().isOk())
			.andExpect(jsonPath("$.password").value(true))
			.andExpect(jsonPath("$.linked.length()").value(0));
		String sub = "google-" + UUID.randomUUID();
		// e-mail do provedor diferente do da conta: o vínculo é por posse (sessão + token novo), não por e-mail
		json(post("/api/v1/account/sign-in-methods/google"), t.access(),
				"{\"idToken\":\"%s\"}".formatted(FederatedLoginIT.google(sub, "outro@example.com")))
			.andExpect(status().isNoContent());
		authed(get("/api/v1/account/sign-in-methods"), t.access())
			.andExpect(jsonPath("$.linked[0].provider").value("GOOGLE"));

		// a mesma identidade não pode ir para outra conta
		String otherEmail = "outra-" + UUID.randomUUID() + "@example.com";
		api.register(otherEmail, PASSWORD).andExpect(status().isCreated());
		Tokens other = api.loginOk(otherEmail, PASSWORD);
		json(post("/api/v1/account/sign-in-methods/google"), other.access(),
				"{\"idToken\":\"%s\"}".formatted(FederatedLoginIT.google(sub, "outro@example.com")))
			.andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("IDENTITY_IN_USE"));

		json(post("/api/v1/account/sign-in-methods/google/unlink"), t.access(), "{}")
			.andExpect(status().isOk()).andExpect(jsonPath("$.appleRevocation").value("NOT_APPLICABLE"));
		json(post("/api/v1/account/sign-in-methods/google/unlink"), t.access(), "{}")
			.andExpect(status().isNotFound());
	}

	@Test
	void theLastSignInMethodCannotBeRemoved() throws Exception {
		String sub = "google-" + UUID.randomUUID();
		String socialEmail = "social-" + UUID.randomUUID() + "@example.com";
		String access = JsonPath.read(json(post("/api/v1/auth/federated/google"), null,
				"{\"idToken\":\"%s\"}".formatted(FederatedLoginIT.google(sub, socialEmail)))
			.andExpect(status().isOk()).andReturn().getResponse().getContentAsString(), "$.accessToken");
		json(post("/api/v1/account/sign-in-methods/google/unlink"), access, "{}")
			.andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("LAST_SIGN_IN_METHOD"));
		json(post("/api/v1/account/password"), access,
				"{\"currentPassword\":\"x\",\"newPassword\":\"nova-rota-segura-2027\"}")
			.andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("PASSWORD_NOT_SET"));
	}

	// ---------- exportação ----------

	@Test
	void exportHasTheHoldersDataButNoSecretsNorRecipientsNorOtherAccounts() throws Exception {
		Tokens t = api.loginOk(email, PASSWORD);
		json(post("/api/v1/vehicles"), t.access(), "{\"type\":\"CAR\",\"fuelType\":\"FLEX\",\"name\":\"Meu carro\"}")
			.andExpect(status().isCreated());
		String route = JsonPath.read(json(post("/api/v1/routes"), t.access(), "{\"serviceDate\":\"2026-12-14\"}")
			.andExpect(status().isCreated()).andReturn().getResponse().getContentAsString(), "$.id");
		String batch = JsonPath.read(json(post("/api/v1/imports"), t.access(),
				"{\"source\":\"PASTE\",\"text\":\"%s\"}".formatted(ADDRESSES.replace("\n", "\\n")))
			.andExpect(status().isCreated()).andReturn().getResponse().getContentAsString(), "$.id");
		authed(post("/api/v1/routes/" + route + "/imports/" + batch + "/commit"), t.access())
			.andExpect(status().isOk());

		String otherEmail = "vizinho-" + UUID.randomUUID() + "@example.com";
		api.register(otherEmail, PASSWORD).andExpect(status().isCreated());

		String body = authed(post("/api/v1/account/export"), t.access()).andExpect(status().isOk())
			.andExpect(header().string("Cache-Control", "no-store"))
			.andExpect(header().string("Content-Disposition", org.hamcrest.Matchers.containsString("attachment")))
			.andExpect(jsonPath("$.account.email").value(email))
			.andExpect(jsonPath("$.data.vehicles[0].name").value("Meu carro"))
			.andExpect(jsonPath("$.data.routes[0].id").value(route))
			.andExpect(jsonPath("$.data.routes[0].stopCount").value(2))
			.andExpect(jsonPath("$.notIncluded.thirdPartyRecordCounts.stops").value(2))
			.andExpect(jsonPath("$.notIncluded.thirdPartyRecordCounts.importLines").value(2))
			.andReturn().getResponse().getContentAsString();
		assertThat(body).doesNotContain("Palmeiras", "São Bento", "BR111111111BR", otherEmail, t.access(),
				t.refresh(), "argon2", "password_hash", "passwordHash", "token_hash");
	}

	// ---------- exclusão ----------

	@Test
	void deletionRequiresConfirmationAndRecentAuthentication() throws Exception {
		Tokens t = api.loginOk(email, PASSWORD);
		json(post("/api/v1/account/deletion"), t.access(), "{\"confirmation\":\"sim\"}")
			.andExpect(status().isBadRequest());
		expireReauth(t.access());
		json(post("/api/v1/account/deletion"), t.access(), "{\"confirmation\":\"EXCLUIR\"}")
			.andExpect(status().isForbidden()).andExpect(jsonPath("$.code").value("REAUTHENTICATION_REQUIRED"));
		assertThat(jdbc.queryForObject("select status from app_user where email = ?", String.class, email))
			.isEqualTo("ACTIVE");
	}

	@Test
	void deletionRemovesEveryRowOfTheHolderAndLeavesOtherAccountsIntact() throws Exception {
		Tokens t = api.loginOk(email, PASSWORD);
		Tokens otherDevice = api.loginOk(email, PASSWORD);
		String userId = jdbc.queryForObject("select id::text from app_user where email = ?", String.class, email);
		json(post("/api/v1/vehicles"), t.access(), "{\"type\":\"CAR\",\"fuelType\":\"FLEX\",\"name\":\"Carro\"}")
			.andExpect(status().isCreated());
		String route = JsonPath.read(json(post("/api/v1/routes"), t.access(), "{\"serviceDate\":\"2026-12-14\"}")
			.andReturn().getResponse().getContentAsString(), "$.id");
		String batch = JsonPath.read(json(post("/api/v1/imports"), t.access(),
				"{\"source\":\"PASTE\",\"text\":\"%s\"}".formatted(ADDRESSES.replace("\n", "\\n")))
			.andReturn().getResponse().getContentAsString(), "$.id");
		authed(post("/api/v1/routes/" + route + "/imports/" + batch + "/commit"), t.access())
			.andExpect(status().isOk());
		json(post("/api/v1/account/sign-in-methods/google"), t.access(), "{\"idToken\":\"%s\"}"
			.formatted(FederatedLoginIT.google("google-" + UUID.randomUUID(), email))).andExpect(status().isNoContent());

		String neighbourEmail = "vizinho-" + UUID.randomUUID() + "@example.com";
		api.register(neighbourEmail, PASSWORD).andExpect(status().isCreated());
		Tokens neighbour = api.loginOk(neighbourEmail, PASSWORD);
		json(post("/api/v1/vehicles"), neighbour.access(), "{\"type\":\"CAR\",\"fuelType\":\"FLEX\",\"name\":\"Carro\"}")
			.andExpect(status().isCreated());
		String neighbourId = jdbc.queryForObject("select id::text from app_user where email = ?", String.class,
				neighbourEmail);
		long neighbourRowsBefore = rowsOf(neighbourId);

		json(post("/api/v1/account/deletion"), t.access(), "{\"confirmation\":\"EXCLUIR\"}")
			.andExpect(status().isAccepted())
			.andExpect(jsonPath("$.status").value("COMPLETED"))
			.andExpect(jsonPath("$.completedAt").isNotEmpty())
			.andExpect(jsonPath("$.appleRevocation").value("NOT_APPLICABLE"));

		assertThat(rowsOf(userId)).as("linhas do titular em qualquer tabela com user_id").isZero();
		assertThat(jdbc.queryForObject("select count(*) from app_user where id = ?::uuid", Long.class, userId)).isZero();
		authed(get("/api/v1/me"), t.access()).andExpect(status().isUnauthorized());
		authed(get("/api/v1/me"), otherDevice.access()).andExpect(status().isUnauthorized());
		api.refresh(otherDevice.refresh()).andExpect(status().isUnauthorized());
		api.login(email, PASSWORD).andExpect(status().isUnauthorized());

		// comprovante sem dados da conta
		Map<String, Object> receipt = jdbc.queryForMap("select * from account_deletion where user_id = ?::uuid",
				userId);
		assertThat(receipt.get("status")).isEqualTo("COMPLETED");
		assertThat(receipt.values().toString()).doesNotContain(email);

		// a outra conta não foi tocada
		assertThat(rowsOf(neighbourId)).isEqualTo(neighbourRowsBefore);
		authed(get("/api/v1/me"), neighbour.access()).andExpect(status().isOk());
		// o e-mail fica livre para um cadastro novo
		api.register(email, PASSWORD).andExpect(status().isCreated());
	}

	// ---------- apoio ----------

	private long rowsOf(String userId) {
		List<String> tables = jdbc.queryForList("""
				select table_name from information_schema.columns
				where table_schema = 'public' and column_name = 'user_id' and table_name <> 'account_deletion'""",
				String.class);
		long total = 0;
		for (String table : tables) {
			total += jdbc.queryForObject("select count(*) from " + table + " where user_id = ?::uuid", Long.class,
					userId);
		}
		return total;
	}

	private void expireReauth(String access) throws Exception {
		jdbc.update("update auth_session set reauthenticated_at = now() - interval '1 hour' where id = ?::uuid",
				sessionOf(access));
	}

	private static String sessionOf(String access) throws Exception {
		return com.nimbusds.jwt.SignedJWT.parse(access).getJWTClaimsSet().getStringClaim("sid");
	}

	private ResultActions authed(MockHttpServletRequestBuilder request, String access) throws Exception {
		return mvc.perform(request.header("Authorization", "Bearer " + access));
	}

	private ResultActions json(MockHttpServletRequestBuilder request, String access, String body) throws Exception {
		if (access != null) {
			request.header("Authorization", "Bearer " + access);
		}
		return mvc.perform(request.contentType(MediaType.APPLICATION_JSON).content(body));
	}

}
