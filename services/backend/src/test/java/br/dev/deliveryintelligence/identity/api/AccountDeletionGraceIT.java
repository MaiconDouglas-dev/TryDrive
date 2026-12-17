package br.dev.deliveryintelligence.identity.api;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.util.UUID;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.web.servlet.MockMvc;

import br.dev.deliveryintelligence.TestcontainersConfiguration;
import br.dev.deliveryintelligence.identity.api.AuthApi.Tokens;
import br.dev.deliveryintelligence.identity.application.AccountDeletionPurger;

/**
 * Exclusão com carência: a conta fica bloqueada na hora, a resposta diz PENDING (não declara uma remoção que não
 * aconteceu) e o job remove quando o prazo vence.
 */
@SpringBootTest(properties = { "di.identity.rate-limit.requests-per-ip=100000",
		"di.identity.account-deletion.grace=7d", "di.identity.account-deletion.purge-interval=1h" })
@AutoConfigureMockMvc
@Import(TestcontainersConfiguration.class)
class AccountDeletionGraceIT {

	static final String PASSWORD = "rota-segura-2026";

	@Autowired
	MockMvc mvc;

	@Autowired
	JdbcTemplate jdbc;

	@Autowired
	AccountDeletionPurger purger;

	@Test
	void blockedImmediatelyPendingHonestlyAndPurgedWhenDue() throws Exception {
		AuthApi api = new AuthApi(mvc);
		String email = "carencia-" + UUID.randomUUID() + "@example.com";
		api.register(email, PASSWORD).andExpect(status().isCreated());
		Tokens t = api.loginOk(email, PASSWORD);
		String userId = jdbc.queryForObject("select id::text from app_user where email = ?", String.class, email);

		mvc.perform(post("/api/v1/account/deletion").header("Authorization", "Bearer " + t.access())
			.contentType(MediaType.APPLICATION_JSON).content("{\"confirmation\":\"EXCLUIR\"}"))
			.andExpect(status().isAccepted())
			.andExpect(jsonPath("$.status").value("PENDING"))
			.andExpect(jsonPath("$.completedAt").doesNotExist())
			.andExpect(jsonPath("$.purgeAfter").isNotEmpty());

		assertThat(jdbc.queryForObject("select status from app_user where id = ?::uuid", String.class, userId))
			.isEqualTo("DELETION_PENDING");
		mvc.perform(get("/api/v1/me").header("Authorization", "Bearer " + t.access()))
			.andExpect(status().isUnauthorized());
		api.login(email, PASSWORD).andExpect(status().isUnauthorized());
		api.refresh(t.refresh()).andExpect(status().isUnauthorized());

		purger.purgeDue(); // prazo ainda não venceu: nada muda
		assertThat(jdbc.queryForObject("select count(*) from app_user where id = ?::uuid", Long.class, userId))
			.isOne();

		jdbc.update("update account_deletion set purge_after = now() - interval '1 minute' where user_id = ?::uuid",
				userId);
		purger.purgeDue();
		assertThat(jdbc.queryForObject("select count(*) from app_user where id = ?::uuid", Long.class, userId))
			.isZero();
		assertThat(jdbc.queryForObject("select status from account_deletion where user_id = ?::uuid", String.class,
				userId)).isEqualTo("COMPLETED");
	}

}
