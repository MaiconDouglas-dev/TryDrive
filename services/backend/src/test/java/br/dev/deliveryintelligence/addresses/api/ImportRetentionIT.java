package br.dev.deliveryintelligence.addresses.api;

import static br.dev.deliveryintelligence.TestUsers.bearer;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.util.Map;

import com.jayway.jsonpath.JsonPath;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.ApplicationContext;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;

import tools.jackson.databind.json.JsonMapper;

import br.dev.deliveryintelligence.TestUsers;
import br.dev.deliveryintelligence.TestcontainersConfiguration;
import br.dev.deliveryintelligence.addresses.application.ImportRetentionService;

/** Item 6 (CTO REVIEW 002): limite de lotes abertos e expurgo configurável (desligado por padrão). */
@SpringBootTest(properties = { "di.identity.rate-limit.requests-per-ip=100000", "di.imports.max-open-batches-per-user=3" })
@AutoConfigureMockMvc
@Import(TestcontainersConfiguration.class)
class ImportRetentionIT {

	final JsonMapper json = JsonMapper.builder().build();

	@Autowired
	MockMvc mvc;

	@Autowired
	JdbcTemplate jdbc;

	@Autowired
	ImportRetentionService retention;

	@Autowired
	ApplicationContext context;

	@Test
	void openBatchesPerUserAreLimitedAndCommittingFreesASlot() throws Exception {
		String token = TestUsers.newUserToken(mvc);
		String first = id(batch(token, "Rua A, 1, Centro, Campinas - SP, 13010-000"));
		batch(token, "Rua A, 2, Centro, Campinas - SP, 13010-000");
		batch(token, "Rua A, 3, Centro, Campinas - SP, 13010-000");
		batch(token, "Rua A, 4, Centro, Campinas - SP, 13010-000")
			.andExpect(status().isConflict())
			.andExpect(jsonPath("$.code").value("IMPORT_LIMIT_REACHED"));

		String route = id(send(token, post("/api/v1/routes"), Map.of("serviceDate", "2026-12-20")));
		mvc.perform(post("/api/v1/routes/" + route + "/imports/" + first + "/commit").header("Authorization", bearer(token)))
			.andExpect(status().isOk());
		batch(token, "Rua A, 4, Centro, Campinas - SP, 13010-000").andExpect(status().isCreated());
	}

	@Test
	void purgeDeletesOnlyExpiredBatchesAndKeepsRouteData() throws Exception {
		String token = TestUsers.newUserToken(mvc);
		String stale = id(batch(token, "Rua Velha, 1, Centro, Campinas - SP, 13010-000"));
		String used = id(batch(token, "#BR123456789BR Rua Usada, 2, Centro, Campinas - SP, 13010-000"));
		String fresh = id(batch(token, "Rua Nova, 3, Centro, Campinas - SP, 13010-000"));
		String route = id(send(token, post("/api/v1/routes"), Map.of("serviceDate", "2026-12-20")));
		mvc.perform(post("/api/v1/routes/" + route + "/imports/" + used + "/commit").header("Authorization", bearer(token)))
			.andExpect(status().isOk());

		jdbc.update("update import_batch set created_at = now() - interval '8 days' where id = ?::uuid", stale);
		jdbc.update("update import_batch set committed_at = now() - interval '31 days' where id = ?::uuid", used);

		var result = retention.purgeExpired();

		assertThat(result.uncommitted()).isGreaterThanOrEqualTo(1);
		assertThat(result.committed()).isGreaterThanOrEqualTo(1);
		assertThat(count("select count(*) from import_batch where id in (?::uuid, ?::uuid)", stale, used)).isZero();
		assertThat(count("select count(*) from import_line where batch_id in (?::uuid, ?::uuid)", stale, used)).isZero();
		assertThat(count("select count(*) from import_batch where id = ?::uuid", fresh)).isEqualTo(1);
		// A rota continua inteira; a encomenda só perde a referência ao lote de origem.
		assertThat(count("select count(*) from parcel where route_id = ?::uuid and import_batch_id is null", route)).isEqualTo(1);
		assertThat(count("select count(*) from stop where route_id = ?::uuid", route)).isEqualTo(1);
	}

	@Test
	void scheduledPurgeIsOffByDefault() {
		assertThat(context.containsBean("importRetentionJob")).as("expurgo agendado sem aprovação da política").isFalse();
	}

	private int count(String sql, Object... args) {
		return jdbc.queryForObject(sql, Integer.class, args);
	}

	private ResultActions batch(String token, String text) throws Exception {
		return send(token, post("/api/v1/imports"), Map.of("source", "PASTE", "text", text));
	}

	private ResultActions send(String token, org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder request,
			Map<String, ?> body) throws Exception {
		return mvc.perform(request.header("Authorization", bearer(token)).contentType(MediaType.APPLICATION_JSON)
			.content(json.writeValueAsString(body)));
	}

	private static String id(ResultActions result) throws Exception {
		return JsonPath.read(result.andReturn().getResponse().getContentAsString(), "$.id");
	}

}
