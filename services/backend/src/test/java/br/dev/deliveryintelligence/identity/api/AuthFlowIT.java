package br.dev.deliveryintelligence.identity.api;

import static org.assertj.core.api.Assertions.assertThat;
import static org.hamcrest.Matchers.greaterThan;
import static org.hamcrest.Matchers.matchesPattern;
import static org.hamcrest.Matchers.startsWith;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.util.UUID;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.test.web.servlet.MockMvc;

import br.dev.deliveryintelligence.TestcontainersConfiguration;

@SpringBootTest(properties = "di.identity.rate-limit.requests-per-ip=100000")
@AutoConfigureMockMvc
@Import(TestcontainersConfiguration.class)
class AuthFlowIT {

	static final String PASSWORD = "rota-segura-2026";

	@Autowired
	MockMvc mvc;

	@Autowired
	JdbcTemplate jdbc;

	@Autowired
	JwtDecoder jwtDecoder;

	AuthApi api;

	String email;

	@BeforeEach
	void setUp() {
		api = new AuthApi(mvc);
		email = "entregador-" + UUID.randomUUID() + "@example.com";
	}

	@Test
	void registerStoresOnlyArgon2HashAndNormalizedEmail() throws Exception {
		api.register("  " + email.toUpperCase() + " ", PASSWORD)
			.andExpect(status().isCreated())
			.andExpect(jsonPath("$.userId").isNotEmpty());

		String hash = jdbc.queryForObject("select password_hash from app_user where email = ?", String.class, email);
		assertThat(hash).startsWith("{argon2@SpringSecurity_v5_8}$argon2id$").doesNotContain(PASSWORD);
	}

	@Test
	void duplicateEmailIsRejectedEvenWithDifferentCase() throws Exception {
		api.register(email, PASSWORD).andExpect(status().isCreated());
		api.register(email.toUpperCase(), PASSWORD)
			.andExpect(status().isConflict())
			.andExpect(jsonPath("$.code").value("EMAIL_UNAVAILABLE"));
	}

	@Test
	void weakPasswordAndInvalidEmailAreRejected() throws Exception {
		api.register(email, "senha123")
			.andExpect(status().isBadRequest())
			.andExpect(jsonPath("$.code").value("WEAK_PASSWORD"))
			.andExpect(jsonPath("$.reason").value("TOO_COMMON"));
		api.register("nao-e-email", PASSWORD)
			.andExpect(status().isBadRequest())
			.andExpect(jsonPath("$.code").value("INVALID_EMAIL"));
	}

	@Test
	void loginReturnsShortLivedJwtAndOpaqueRefreshToken() throws Exception {
		api.register(email, PASSWORD);

		String body = api.login(email, PASSWORD)
			.andExpect(status().isOk())
			.andExpect(header().string("Cache-Control", org.hamcrest.Matchers.containsString("no-store")))
			.andExpect(jsonPath("$.tokenType").value("Bearer"))
			.andExpect(jsonPath("$.expiresIn").value(greaterThan(800)))
			.andExpect(jsonPath("$.refreshToken").value(matchesPattern("[A-Za-z0-9_-]{43}")))
			.andReturn().getResponse().getContentAsString();

		var jwt = jwtDecoder.decode(AuthApi.Tokens.from(body).access());
		String userId = jdbc.queryForObject("select id::text from app_user where email = ?", String.class, email);
		assertThat(jwt.getSubject()).isEqualTo(userId);
		assertThat(jwt.getHeaders()).containsEntry("alg", "RS256").containsKey("kid");
		assertThat(jwt.getClaims()).doesNotContainKey("email");

		Integer stored = jdbc.queryForObject("""
				select count(*) from refresh_token t join app_user u on u.id = t.user_id
				where u.email = ? and length(t.token_hash) = 64""", Integer.class, email);
		assertThat(stored).isEqualTo(1);
	}

	@Test
	void wrongPasswordAndUnknownEmailGetTheSameAnswer() throws Exception {
		api.register(email, PASSWORD);
		api.login(email, "senha-errada-123")
			.andExpect(status().isUnauthorized())
			.andExpect(jsonPath("$.code").value("INVALID_CREDENTIALS"));
		api.login("ninguem-" + email, PASSWORD)
			.andExpect(status().isUnauthorized())
			.andExpect(jsonPath("$.code").value("INVALID_CREDENTIALS"));
	}

	@Test
	void disabledAccountCannotLogin() throws Exception {
		api.register(email, PASSWORD);
		jdbc.update("update app_user set status = 'DISABLED' where email = ?", email);
		api.login(email, PASSWORD).andExpect(status().isUnauthorized());
	}

	@Test
	void refreshRotatesTokens() throws Exception {
		api.register(email, PASSWORD);
		var first = api.loginOk(email, PASSWORD);

		var second = AuthApi.Tokens.from(api.refresh(first.refresh())
			.andExpect(status().isOk())
			.andReturn().getResponse().getContentAsString());

		assertThat(second.refresh()).isNotEqualTo(first.refresh());
		api.refresh(second.refresh()).andExpect(status().isOk());
	}

	@Test
	void reusingARotatedRefreshTokenRevokesTheWholeFamily() throws Exception {
		api.register(email, PASSWORD);
		var stolen = api.loginOk(email, PASSWORD);
		var legit = AuthApi.Tokens.from(api.refresh(stolen.refresh()).andReturn().getResponse().getContentAsString());

		api.refresh(stolen.refresh())
			.andExpect(status().isUnauthorized())
			.andExpect(jsonPath("$.code").value("INVALID_REFRESH_TOKEN"));

		// O token legítimo mais recente também morre: o atacante e a vítima precisam entrar de novo.
		api.refresh(legit.refresh()).andExpect(status().isUnauthorized());
		Integer reuseMarks = jdbc.queryForObject("""
				select count(*) from refresh_token t join app_user u on u.id = t.user_id
				where u.email = ? and t.revoke_reason = 'REUSE_DETECTED'""", Integer.class, email);
		assertThat(reuseMarks).isEqualTo(1);
	}

	@Test
	void logoutRevokesTheRefreshTokenAndIsIdempotent() throws Exception {
		api.register(email, PASSWORD);
		var tokens = api.loginOk(email, PASSWORD);

		api.logout(tokens.refresh()).andExpect(status().isNoContent());
		api.logout(tokens.refresh()).andExpect(status().isNoContent());
		api.logout("token-que-nao-existe").andExpect(status().isNoContent());

		api.refresh(tokens.refresh()).andExpect(status().isUnauthorized());
	}

	@Test
	void logoutAllRevokesEverySessionOfTheUserOnly() throws Exception {
		api.register(email, PASSWORD);
		var phone = api.loginOk(email, PASSWORD);
		var tablet = api.loginOk(email, PASSWORD);
		String other = "outro-" + email;
		api.register(other, PASSWORD);
		var otherUser = api.loginOk(other, PASSWORD);

		api.logoutAll(phone.access()).andExpect(status().isNoContent());

		api.refresh(phone.refresh()).andExpect(status().isUnauthorized());
		api.refresh(tablet.refresh()).andExpect(status().isUnauthorized());
		api.refresh(otherUser.refresh()).andExpect(status().isOk());
	}

	@Test
	void protectedEndpointRequiresValidBearerToken() throws Exception {
		mvc.perform(org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post("/api/v1/auth/logout-all"))
			.andExpect(status().isUnauthorized())
			.andExpect(header().string("WWW-Authenticate", startsWith("Bearer")));
		api.logoutAll("abc.def.ghi").andExpect(status().isUnauthorized());
	}

	@Test
	void repeatedLoginFailuresAreThrottledPerAccount() throws Exception {
		api.register(email, PASSWORD);
		for (int i = 0; i < 5; i++) {
			api.login(email, "senha-errada-" + i).andExpect(status().isUnauthorized());
		}
		// Bloqueado mesmo com a senha certa, até a janela expirar.
		api.login(email, PASSWORD)
			.andExpect(status().isTooManyRequests())
			.andExpect(header().exists("Retry-After"))
			.andExpect(jsonPath("$.code").value("RATE_LIMITED"));
	}

	@Test
	void malformedRequestsAreRejectedWithoutTouchingTheDatabase() throws Exception {
		api.refresh("curto").andExpect(status().isUnauthorized());
		mvc.perform(org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post("/api/v1/auth/login")
			.contentType("application/json").content("{}"))
			.andExpect(status().isBadRequest());
	}

}
