package br.dev.deliveryintelligence.identity.api;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.time.Duration;
import java.time.Instant;
import java.util.List;
import java.util.concurrent.CopyOnWriteArrayList;

import br.dev.deliveryintelligence.MutableClock;
import br.dev.deliveryintelligence.TestcontainersConfiguration;
import br.dev.deliveryintelligence.identity.application.PasswordResetMailer;
import org.junit.jupiter.api.BeforeEach;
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
import org.springframework.test.web.servlet.MockMvc;

/**
 * CTO REVIEW 009, M6: recuperação de senha. O e-mail é capturado em memória (adaptador de teste); nenhum envio real.
 */
@SpringBootTest(properties = { "di.identity.rate-limit.requests-per-ip=100000",
		"di.identity.password-reset.mail-adapter=none" })
@AutoConfigureMockMvc
@Import({ TestcontainersConfiguration.class, PasswordResetIT.Config.class })
@ExtendWith(OutputCaptureExtension.class)
class PasswordResetIT {

	static final String PASSWORD = "rota-segura-2026";

	static final String NEW_PASSWORD = "nova-rota-segura-2027";

	@TestConfiguration(proxyBeanMethods = false)
	static class Config {

		@Bean
		@Primary
		MutableClock mutableClock() {
			return new MutableClock(Instant.now());
		}

		@Bean
		CapturingMailer capturingMailer() {
			return new CapturingMailer();
		}

	}

	static class CapturingMailer implements PasswordResetMailer {

		final List<PasswordResetMail> sent = new CopyOnWriteArrayList<>();

		@Override
		public void send(PasswordResetMail mail) {
			sent.add(mail);
		}

	}

	@Autowired
	MockMvc mvc;

	@Autowired
	MutableClock clock;

	@Autowired
	CapturingMailer mailer;

	AuthApi api;

	@BeforeEach
	void setUp() {
		api = new AuthApi(mvc);
		mailer.sent.clear();
	}

	private String requestToken(String email) throws Exception {
		api.forgot(email).andExpect(status().isAccepted());
		assertThat(mailer.sent).hasSize(1);
		var mail = mailer.sent.getFirst();
		assertThat(mail.to()).isEqualTo(email);
		assertThat(mail.link()).endsWith("token=" + mail.token());
		return mail.token();
	}

	@Test
	void sameResponseForUnknownAndKnownAccountsAndOnlyOwnerGetsMail() throws Exception {
		api.register("recupera@example.com", PASSWORD).andExpect(status().isCreated());

		api.forgot("ninguem@example.com").andExpect(status().isAccepted());
		api.forgot("nao-e-email").andExpect(status().isAccepted());
		assertThat(mailer.sent).isEmpty();

		api.forgot("recupera@example.com").andExpect(status().isAccepted());
		assertThat(mailer.sent).hasSize(1);
	}

	@Test
	void resetChangesPasswordRevokesSessionsAndTokenIsSingleUse(CapturedOutput output) throws Exception {
		api.register("unico@example.com", PASSWORD);
		var session = api.loginOk("unico@example.com", PASSWORD);
		String token = requestToken("unico@example.com");

		api.reset(token, NEW_PASSWORD).andExpect(status().isNoContent());

		api.login("unico@example.com", PASSWORD).andExpect(status().isUnauthorized());
		api.login("unico@example.com", NEW_PASSWORD).andExpect(status().isOk());
		api.refresh(session.refresh()).andExpect(status().isUnauthorized()); // sessões antigas revogadas
		// CTO REVIEW 010, 1.2: o access token já emitido também deixa de valer na hora
		mvc.perform(org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get("/api/v1/me")
			.header("Authorization", "Bearer " + session.access())).andExpect(status().isUnauthorized());
		api.reset(token, "outra-senha-segura-2028")
			.andExpect(status().isBadRequest())
			.andExpect(jsonPath("$.code").value("RESET_TOKEN_INVALID"));
		assertThat(output.getAll()).doesNotContain(token).doesNotContain("unico@example.com");
	}

	@Test
	void expiredLinkIsRejectedWithOwnCode() throws Exception {
		api.register("vence@example.com", PASSWORD);
		String token = requestToken("vence@example.com");
		clock.advance(Duration.ofMinutes(31));

		api.reset(token, NEW_PASSWORD)
			.andExpect(status().isBadRequest())
			.andExpect(jsonPath("$.code").value("RESET_TOKEN_EXPIRED"));
		api.login("vence@example.com", PASSWORD).andExpect(status().isOk());
	}

	@Test
	void weakPasswordDoesNotConsumeTheToken() throws Exception {
		api.register("fraca@example.com", PASSWORD);
		String token = requestToken("fraca@example.com");

		api.reset(token, "123").andExpect(status().isBadRequest()).andExpect(jsonPath("$.code").value("WEAK_PASSWORD"));
		api.reset(token, NEW_PASSWORD).andExpect(status().isNoContent());
	}

	@Test
	void newRequestInvalidatesPreviousLink() throws Exception {
		api.register("dois@example.com", PASSWORD);
		String first = requestToken("dois@example.com");
		mailer.sent.clear();
		String second = requestToken("dois@example.com");

		api.reset(first, NEW_PASSWORD).andExpect(jsonPath("$.code").value("RESET_TOKEN_INVALID"));
		api.reset(second, NEW_PASSWORD).andExpect(status().isNoContent());
	}

	@Test
	void requestsPerAccountAreLimitedWithoutChangingTheResponse() throws Exception {
		api.register("limite@example.com", PASSWORD);
		for (int i = 0; i < 5; i++) {
			api.forgot("limite@example.com").andExpect(status().isAccepted());
		}
		assertThat(mailer.sent).hasSize(3);
	}

	@Test
	void malformedOrUnknownTokenIsInvalid() throws Exception {
		api.reset("curto", NEW_PASSWORD).andExpect(jsonPath("$.code").value("RESET_TOKEN_INVALID"));
		api.reset("A".repeat(43), NEW_PASSWORD).andExpect(jsonPath("$.code").value("RESET_TOKEN_INVALID"));
	}

}
