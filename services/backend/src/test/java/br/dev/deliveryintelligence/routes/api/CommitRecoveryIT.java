package br.dev.deliveryintelligence.routes.api;

import static br.dev.deliveryintelligence.TestUsers.bearer;
import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.util.LinkedHashMap;
import java.util.Map;

import com.jayway.jsonpath.JsonPath;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.Timeout;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;

import tools.jackson.databind.json.JsonMapper;

import br.dev.deliveryintelligence.TestCommits;
import br.dev.deliveryintelligence.TestUsers;
import br.dev.deliveryintelligence.TestcontainersConfiguration;

/** Contrato da confirmação e da recuperação (ADR-0011), com a configuração padrão. A concorrência está em LateCommitIT. */
@SpringBootTest(properties = "di.identity.rate-limit.requests-per-ip=100000")
@AutoConfigureMockMvc
@Import(TestcontainersConfiguration.class)
@Timeout(60)
class CommitRecoveryIT {

	final JsonMapper json = JsonMapper.builder().build();

	@Autowired
	MockMvc mvc;

	@Autowired
	JdbcTemplate jdbc;

	@Autowired
	PlatformTransactionManager transactions;

	String token;

	String route;

	String batch;

	final String key = TestCommits.newKey();

	@BeforeEach
	void setUp() throws Exception {
		token = TestUsers.newUserToken(mvc);
		route = newRoute(token);
		batch = id(send(token, post("/api/v1/imports"),
				Map.of("source", "PASTE", "text", "Rua São Bento, 20, Centro, Campinas - SP, 13010-200")));
	}

	@Test
	void commitWithoutVersionOrKeyIsRefusedAndChangesNothing() throws Exception {
		String path = "/api/v1/routes/" + route + "/imports/" + batch + "/commit";
		refused(mvc.perform(post(path).header("Authorization", bearer(token)).header("Idempotency-Key", key)), "version");
		refused(mvc.perform(post(path + "?version=-1").header("Authorization", bearer(token)).header("Idempotency-Key", key)),
				"version");
		refused(mvc.perform(post(path + "?version=0").header("Authorization", bearer(token))), "Idempotency-Key");
		for (String invalid : new String[] { "curta", "com espaço na chave", "x".repeat(101) }) {
			refused(mvc.perform(post(path + "?version=0").header("Authorization", bearer(token))
				.header("Idempotency-Key", invalid)), "Idempotency-Key");
		}
		mvc.perform(post(path + "?version=abc").header("Authorization", bearer(token)).header("Idempotency-Key", key))
			.andExpect(status().isBadRequest())
			// Texto no lugar de número: código que a API já usa para parâmetro com tipo errado.
			.andExpect(jsonPath("$.code").value("INVALID_PARAMETER"));
		assertUntouched();
	}

	@Test
	void recoveryWithoutARequiredFieldIsRefusedAndChangesNothing() throws Exception {
		for (String field : new String[] { "version", "routeId", "onDuplicateParcel" }) {
			Map<String, Object> body = intent(route, 0, "REJECT");
			body.remove(field);
			refused(recover(token, body, key), field);
		}
		refused(send(token, post("/api/v1/imports/" + batch + "/commit-recovery"), intent(route, 0, "REJECT")),
				"Idempotency-Key");
		assertUntouched();
	}

	@Test
	void futureVersionIsRefusedAndChangesNothing() throws Exception {
		recover(token, intent(route, 1, "REJECT"), key).andExpect(status().isConflict())
			.andExpect(jsonPath("$.code").value("VERSION_CONFLICT"));
		TestCommits.commit(mvc, token, route, batch, "REJECT", 1, key).andExpect(status().isConflict())
			.andExpect(jsonPath("$.code").value("VERSION_CONFLICT"));
		assertUntouched();
	}

	/** A mesma chave com rota, versão ou política diferente: recusada antes de "lote já usado", nas duas operações. */
	@Test
	void sameKeyWithAnotherIntentIsRefused() throws Exception {
		commit().andExpect(status().isOk());
		commit().andExpect(jsonPath("$.code").value("IMPORT_ALREADY_COMMITTED"));
		String other = newRoute(token);
		TestCommits.commit(mvc, token, other, batch, "REJECT", 0, key).andExpect(status().isConflict())
			.andExpect(jsonPath("$.code").value("IDEMPOTENCY_KEY_REUSED"));
		TestCommits.commit(mvc, token, route, batch, "REJECT", 1, key)
			.andExpect(jsonPath("$.code").value("IDEMPOTENCY_KEY_REUSED"));
		TestCommits.commit(mvc, token, route, batch, "SKIP", 0, key)
			.andExpect(jsonPath("$.code").value("IDEMPOTENCY_KEY_REUSED"));
		for (var intent : java.util.List.of(intent(other, 0, "REJECT"), intent(route, 1, "REJECT"), intent(route, 0, "SKIP"))) {
			recover(token, intent, key).andExpect(status().isConflict())
				.andExpect(jsonPath("$.code").value("IDEMPOTENCY_KEY_REUSED"));
		}
		recover(token, intent(route, 0, "REJECT"), key).andExpect(jsonPath("$.attempt").value("OWN"));
	}

	/** Outro aparelho venceu, com outra rota: a resposta mostra a rota dele e não revela a chave. */
	@Test
	void anotherDeviceWonAndItsKeyIsNotExposed() throws Exception {
		commit().andExpect(status().isOk());
		String body = recover(token, intent(newRoute(token), 0, "SKIP"), TestCommits.newKey()).andExpect(status().isOk())
			.andExpect(jsonPath("$.outcome").value("COMMITTED"))
			.andExpect(jsonPath("$.committedRouteId").value(route))
			.andExpect(jsonPath("$.attempt").value("OTHER"))
			.andExpect(jsonPath("$.batch.committedRouteId").value(route))
			.andReturn().getResponse().getContentAsString();
		assertThat(body).doesNotContain(key);
	}

	/** Lote confirmado antes da V19: não há tentativa gravada, e o servidor diz que não sabe de quem é. */
	@Test
	void legacyCommitHasUnknownAttempt() throws Exception {
		commit().andExpect(status().isOk());
		jdbc.update("update import_batch set commit_key = null, commit_version = null, commit_policy = null where id = ?::uuid",
				batch);
		recover(token, intent(route, 0, "REJECT"), key).andExpect(status().isOk())
			.andExpect(jsonPath("$.outcome").value("COMMITTED"))
			.andExpect(jsonPath("$.committedRouteId").value(route))
			.andExpect(jsonPath("$.attempt").value("UNKNOWN"));
		commit().andExpect(jsonPath("$.code").value("IMPORT_ALREADY_COMMITTED"));
	}

	/** O banco não aceita tentativa pela metade. */
	@Test
	void partialAttemptIsRefusedByTheDatabase() {
		assertThatThrownBy(() -> jdbc.update("update import_batch set commit_key = 'chave-sozinha' where id = ?::uuid", batch))
			.isInstanceOf(DataIntegrityViolationException.class);
	}

	/** Rota arquivada depois da confirmação: o lote continua usado, e a recuperação ainda diz por qual rota. */
	@Test
	void archivedRouteStillAnswersCommitted() throws Exception {
		commit().andExpect(status().isOk());
		mvc.perform(delete("/api/v1/routes/" + route).header("Authorization", bearer(token)))
			.andExpect(status().is2xxSuccessful());
		recover(token, intent(route, 0, "REJECT"), key).andExpect(jsonPath("$.outcome").value("COMMITTED"))
			.andExpect(jsonPath("$.committedRouteId").value(route));
		TestCommits.commit(mvc, token, newRoute(token), batch, "REJECT", 1, TestCommits.newKey())
			.andExpect(jsonPath("$.code").value("IMPORT_ALREADY_COMMITTED"));
	}

	@Test
	void anotherUserCanNeitherReadNorInvalidate() throws Exception {
		String intruder = TestUsers.newUserToken(mvc);
		recover(intruder, intent(newRoute(intruder), 0, "REJECT"), key).andExpect(status().isNotFound());
		assertUntouched();
		commit().andExpect(status().isOk());
		recover(intruder, intent(route, 0, "REJECT"), key).andExpect(status().isNotFound());
	}

	/**
	 * Trava ocupada além do limite padrão de 1 s: 503 próprio, com espera de 2 s, sem mudar o lote. O limite não fica na
	 * conexão devolvida ao pool.
	 */
	@Test
	void lockWaitEndsWithAnUnknownStatus() throws Exception {
		long waited = new TransactionTemplate(transactions).execute(tx -> {
			jdbc.queryForList("select id from import_batch where id = ?::uuid for update", batch);
			try {
				long start = System.nanoTime();
				// Outra thread: o MockMvc aqui entraria na transação que segura a trava.
				Thread.ofPlatform().start(rethrowing(() -> recover(token, intent(route, 0, "REJECT"), key)
					.andExpect(status().isServiceUnavailable())
					.andExpect(header().string("Retry-After", "2"))
					.andExpect(jsonPath("$.code").value("COMMIT_STATUS_UNKNOWN")))).join();
				return (System.nanoTime() - start) / 1_000_000;
			}
			catch (InterruptedException ex) {
				throw new IllegalStateException(ex);
			}
		});
		assertThat(failure).isNull();
		assertThat(waited).isGreaterThanOrEqualTo(1000);
		assertUntouched();
		assertThat(jdbc.queryForObject("show lock_timeout", String.class)).isEqualTo("0");
		recover(token, intent(route, 0, "REJECT"), key).andExpect(jsonPath("$.outcome").value("NOT_APPLIED"));
	}

	private volatile Throwable failure;

	private Runnable rethrowing(java.util.concurrent.Callable<?> task) {
		return () -> {
			try {
				task.call();
			}
			catch (Throwable ex) {
				failure = ex;
			}
		};
	}

	// ---------- apoio ----------

	private void assertUntouched() {
		Map<String, Object> row = jdbc.queryForMap(
				"select version, committed_route_id, commit_key from import_batch where id = ?::uuid", batch);
		assertThat(row.get("version")).isEqualTo(0L);
		assertThat(row.get("committed_route_id")).isNull();
		assertThat(row.get("commit_key")).isNull();
	}

	private static void refused(ResultActions result, String field) throws Exception {
		result.andExpect(status().isBadRequest())
			.andExpect(jsonPath("$.code").value("VALIDATION_FAILED"))
			.andExpect(jsonPath("$.field").value(field));
	}

	private static Map<String, Object> intent(String route, long version, String policy) {
		return new LinkedHashMap<>(Map.of("routeId", route, "version", version, "onDuplicateParcel", policy));
	}

	private ResultActions commit() throws Exception {
		return TestCommits.commit(mvc, token, route, batch, "REJECT", 0, key);
	}

	private ResultActions recover(String accessToken, Map<String, ?> body, String idempotencyKey) throws Exception {
		return send(accessToken,
				post("/api/v1/imports/" + batch + "/commit-recovery").header("Idempotency-Key", idempotencyKey), body);
	}

	private ResultActions send(String accessToken,
			org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder request, Map<String, ?> body)
			throws Exception {
		return mvc.perform(request.header("Authorization", bearer(accessToken)).contentType(MediaType.APPLICATION_JSON)
			.content(json.writeValueAsString(body)));
	}

	private String newRoute(String accessToken) throws Exception {
		return id(send(accessToken, post("/api/v1/routes"), Map.of("serviceDate", "2026-12-24")));
	}

	private static String id(ResultActions result) throws Exception {
		return JsonPath.read(result.andReturn().getResponse().getContentAsString(), "$.id");
	}

}
