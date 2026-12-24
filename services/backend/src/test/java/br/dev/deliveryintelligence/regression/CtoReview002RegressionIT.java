package br.dev.deliveryintelligence.regression;

import static br.dev.deliveryintelligence.TestUsers.bearer;
import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.Callable;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;

import com.jayway.jsonpath.JsonPath;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

import tools.jackson.databind.json.JsonMapper;

import br.dev.deliveryintelligence.TestCommits;
import br.dev.deliveryintelligence.TestUsers;
import br.dev.deliveryintelligence.TestcontainersConfiguration;

/**
 * Regressões dos achados da CTO REVIEW 002 (itens 1, 2, 3, 7 e 8). Escritas ANTES das correções: na primeira
 * execução, contra o código anterior, cada uma demonstrou o problema.
 */
@SpringBootTest(properties = "di.identity.rate-limit.requests-per-ip=100000")
@AutoConfigureMockMvc
@Import(TestcontainersConfiguration.class)
class CtoReview002RegressionIT {

	final JsonMapper json = JsonMapper.builder().build();

	@Autowired
	MockMvc mvc;

	@Autowired
	JdbcTemplate jdbc;

	String token;

	@BeforeEach
	void setUp() throws Exception {
		token = TestUsers.newUserToken(mvc);
	}

	// ---------- Item 1: aceitar não pode liberar erro impeditivo ----------

	@Test
	void item1_blockingIssuesCannotBeAccepted() throws Exception {
		String dup = "#BR123123123BR Rua A, 10, Centro, Campinas - SP, 13010-000";
		String batch = batch(dup + "\n" + dup + "\nRua B, 20 - Centro");
		resolve(batch, 2, Map.of("resolution", "ACCEPTED"))
			.andExpect(status().isConflict())
			.andExpect(jsonPath("$.code").value("ISSUE_NOT_ACCEPTABLE"));
		// Sem cidade e sem CEP: precisa de localização, não de aceite.
		resolve(batch, 3, Map.of("resolution", "ACCEPTED"))
			.andExpect(status().isConflict())
			.andExpect(jsonPath("$.code").value("ISSUE_NOT_ACCEPTABLE"));
	}

	@Test
	void item1_acceptedLineIsBlockedAgainWhenABlockingIssueAppearsLater() throws Exception {
		String batch = batch("#BR111111111BR Rua A, 10, Centro, Campinas - SP, 13010-000\n"
				+ "#BR222222222BR Rua B, Centro, Campinas - SP, 13010-100");
		resolve(batch, 2, Map.of("resolution", "ACCEPTED")).andExpect(jsonPath("$.lines[1].status").value("WARNING"));
		// A linha 1 passa a ter o mesmo id de encomenda da linha 2 (aceita): a 2 volta a bloquear.
		resolve(batch, 1, Map.of("resolution", "FIXED", "fields", Map.of("street", "Rua A", "number", "10", "city",
				"Campinas", "state", "SP", "postalCode", "13010000", "parcelId", "BR222222222BR")))
			.andExpect(jsonPath("$.lines[1].status").value("NEEDS_REVIEW"))
			.andExpect(jsonPath("$.readyToCommit").value(false));
	}

	@Test
	void item1_invalidCepWithoutCityAlsoNeedsLocation() throws Exception {
		String batch = batch("Rua A, 10, Centro, CEP 1301-0000");
		mvc.perform(get("/api/v1/imports/" + batch).header("Authorization", bearer(token)))
			.andExpect(jsonPath("$.lines[0].issues[*].code",
					org.hamcrest.Matchers.hasItems("INVALID_CEP", "MISSING_LOCALITY")));
	}

	// ---------- Item 2: linha longa corrigida volta a ser válida ----------

	@Test
	void item2_tooLongLineCanBeRecoveredByFixingIt() throws Exception {
		String batch = batch("Rua " + "x".repeat(400) + ", 1");
		resolve(batch, 1, Map.of("resolution", "FIXED", "fields", Map.of("street", "Rua Curta", "number", "1", "city",
				"Campinas", "state", "SP", "postalCode", "13010000")))
			.andExpect(status().isOk())
			.andExpect(jsonPath("$.lines[0].status").value("OK"))
			.andExpect(jsonPath("$.lines[0].issues").isEmpty())
			.andExpect(jsonPath("$.lines[0].rawTruncated").value(true))
			.andExpect(jsonPath("$.readyToCommit").value(true));
	}

	// ---------- Item 3: encomenda já na rota não é duplicada nem descartada em silêncio ----------

	@Test
	void item3_parcelAlreadyInRouteNeedsAnExplicitDecision() throws Exception {
		String route = JsonPath.read(send(post("/api/v1/routes"), Map.of("serviceDate", "2026-12-20"))
			.andReturn().getResponse().getContentAsString(), "$.id");
		commit(route, batch("#BR555555555BR Rua A, 10, Centro, Campinas - SP, 13010-000"), "").andExpect(status().isOk());

		String second = batch("#BR555555555BR Rua A, 10, Centro, Campinas - SP, 13010-000\n"
				+ "#BR666666666BR Rua B, 20, Centro, Campinas - SP, 13010-100");
		commit(route, second, "")
			.andExpect(status().isConflict())
			.andExpect(jsonPath("$.code").value("PARCEL_ALREADY_IN_ROUTE"))
			.andExpect(jsonPath("$.lineNos[0]").value(1));
		commit(route, second, "?onDuplicateParcel=SKIP")
			.andExpect(status().isOk())
			.andExpect(jsonPath("$.parcelsCreated").value(1))
			.andExpect(jsonPath("$.skippedDuplicateLineNos[0]").value(1));
		Integer copies = jdbc.queryForObject("select count(*) from parcel where route_id = ?::uuid and external_id = 'BR555555555BR'",
				Integer.class, route);
		assertThat(copies).isEqualTo(1);
	}

	// ---------- Item 4: agrupamento textual é indicação preliminar e pode ser desfeito ----------

	@Test
	void item4_textualGroupingIsMarkedAndCanBeOverridden() throws Exception {
		String batch = batch("#BR101010101BR Rua das Palmeiras, 100 - Apto 11 - Centro, Campinas - SP, 13010-000\n"
				+ "#BR202020202BR Rua das Palmeiras, 100 - Apto 52 - Centro, Campinas - SP, 13010-000");
		mvc.perform(get("/api/v1/imports/" + batch).header("Authorization", bearer(token)))
			.andExpect(jsonPath("$.stopGroups.length()").value(1))
			.andExpect(jsonPath("$.stopGroups[0].basis").value("TEXTUAL_KEY"));
		resolve(batch, 2, Map.of("resolution", "PENDING", "standalone", true))
			.andExpect(jsonPath("$.stopGroups.length()").value(2))
			.andExpect(jsonPath("$.lines[1].standalone").value(true));
		String route = JsonPath.read(send(post("/api/v1/routes"), Map.of("serviceDate", "2026-12-20"))
			.andReturn().getResponse().getContentAsString(), "$.id");
		commit(route, batch, "")
			.andExpect(jsonPath("$.stopsCreated").value(2))
			.andExpect(jsonPath("$.route.stops[0].groupingBasis").value("TEXTUAL_KEY"))
			.andExpect(jsonPath("$.route.stops[1].groupingBasis").value("SINGLE"));
	}

	// ---------- Item 7: o banco impede mistura de donos entre lote, linha, rota, parada e encomenda ----------

	@Test
	void item7_databaseRejectsCrossOwnerRows() throws Exception {
		String other = TestUsers.newUserToken(mvc);
		UUID me = userIdOf(token);
		UUID them = userIdOf(other);
		String route = JsonPath.read(send(post("/api/v1/routes"), Map.of("serviceDate", "2026-12-20"))
			.andReturn().getResponse().getContentAsString(), "$.id");
		String body = commit(route, batch("#BR777777777BR Rua A, 10, Centro, Campinas - SP, 13010-000"), "")
			.andReturn().getResponse().getContentAsString();
		String stop = JsonPath.read(body, "$.route.stops[0].id");

		assertThatThrownBy(() -> jdbc.update("""
				insert into stop (id, route_id, user_id, priority, created_at, updated_at, version)
				values (?, ?::uuid, ?, 'NORMAL', now(), now(), 0)""", UUID.randomUUID(), route, them))
			.as("parada de outro dono na minha rota").isInstanceOf(DataIntegrityViolationException.class);
		assertThatThrownBy(() -> jdbc.update("""
				insert into parcel (id, stop_id, route_id, user_id, status, created_at, updated_at, version)
				values (?, ?::uuid, ?::uuid, ?, 'PENDING', now(), now(), 0)""", UUID.randomUUID(), stop, route, them))
			.as("encomenda de outro dono na minha parada").isInstanceOf(DataIntegrityViolationException.class);
		String otherRoute = JsonPath.read(mvc.perform(post("/api/v1/routes").header("Authorization", bearer(other))
			.contentType(MediaType.APPLICATION_JSON).content("{\"serviceDate\":\"2026-12-20\"}"))
			.andReturn().getResponse().getContentAsString(), "$.id");
		assertThatThrownBy(() -> jdbc.update("""
				insert into parcel (id, stop_id, route_id, user_id, status, created_at, updated_at, version)
				values (?, ?::uuid, ?::uuid, ?, 'PENDING', now(), now(), 0)""", UUID.randomUUID(), stop, otherRoute, me))
			.as("encomenda apontando para parada de uma rota e rota de outra").isInstanceOf(DataIntegrityViolationException.class);
		String batch = batch("Rua C, 30, Centro, Campinas - SP, 13010-200");
		assertThatThrownBy(() -> jdbc.update("update import_batch set committed_route_id = ?::uuid where id = ?::uuid",
				otherRoute, batch)).as("lote meu marcado como usado por rota alheia")
			.isInstanceOf(DataIntegrityViolationException.class);
	}

	// ---------- Item 8: idempotência sob concorrência e com payload divergente ----------

	@Test
	void item8_concurrentRetriesWithTheSameKeyAllSucceedAndApplyOnce() throws Exception {
		String parcel = parcelOfNewRoute("#BR888888888BR Rua A, 10, Centro, Campinas - SP, 13010-000");
		String key = "offline-" + UUID.randomUUID();
		int threads = 8;
		CountDownLatch start = new CountDownLatch(1);
		var pool = Executors.newFixedThreadPool(threads);
		List<Future<Integer>> results = new ArrayList<>();
		for (int i = 0; i < threads; i++) {
			Callable<Integer> call = () -> {
				start.await();
				return transition(parcel, Map.of("to", "EN_ROUTE"), key).andReturn().getResponse().getStatus();
			};
			results.add(pool.submit(call));
		}
		start.countDown();
		List<Integer> statuses = new ArrayList<>();
		for (Future<Integer> f : results) {
			statuses.add(f.get());
		}
		pool.shutdown();
		assertThat(statuses).as("todas as tentativas com a mesma chave recebem o resultado original").containsOnly(200);
		Integer events = jdbc.queryForObject("select count(*) from delivery_event where parcel_id = ?::uuid", Integer.class, parcel);
		assertThat(events).isEqualTo(1);
	}

	@Test
	void item8_sameKeyWithDivergentPayloadIsAConflict() throws Exception {
		String parcel = parcelOfNewRoute("#BR999999999BR Rua A, 10, Centro, Campinas - SP, 13010-000");
		transition(parcel, Map.of("to", "EN_ROUTE"), null);
		transition(parcel, Map.of("to", "AT_STOP"), null);
		String key = "offline-" + UUID.randomUUID();
		transition(parcel, Map.of("to", "FAILED", "reason", "RECIPIENT_ABSENT"), key).andExpect(status().isOk());
		transition(parcel, Map.of("to", "FAILED", "reason", "REFUSED"), key)
			.andExpect(status().isConflict())
			.andExpect(jsonPath("$.code").value("IDEMPOTENCY_KEY_REUSED"));
	}

	// ---------- auxiliares ----------

	private String parcelOfNewRoute(String line) throws Exception {
		String route = JsonPath.read(send(post("/api/v1/routes"), Map.of("serviceDate", "2026-12-20"))
			.andReturn().getResponse().getContentAsString(), "$.id");
		return JsonPath.read(commit(route, batch(line), "").andReturn().getResponse().getContentAsString(),
				"$.route.stops[0].parcels[0].id");
	}

	private String batch(String text) throws Exception {
		return JsonPath.read(send(post("/api/v1/imports"), Map.of("source", "PASTE", "text", text))
			.andExpect(status().isCreated()).andReturn().getResponse().getContentAsString(), "$.id");
	}

	private ResultActions resolve(String batch, int line, Map<String, Object> body) throws Exception {
		return send(put("/api/v1/imports/" + batch + "/lines/" + line), body);
	}

	private ResultActions commit(String route, String batch, String query) throws Exception {
		return TestCommits.commit(mvc, token, route, batch, query.contains("SKIP") ? "SKIP" : "REJECT");
	}

	private ResultActions transition(String parcel, Map<String, Object> body, String key) throws Exception {
		MockHttpServletRequestBuilder request = post("/api/v1/parcels/" + parcel + "/transitions");
		if (key != null) {
			request.header("Idempotency-Key", key);
		}
		return send(request, body);
	}

	private ResultActions send(MockHttpServletRequestBuilder request, Map<String, ?> body) throws Exception {
		return mvc.perform(request.header("Authorization", bearer(token)).contentType(MediaType.APPLICATION_JSON)
			.content(json.writeValueAsString(body)));
	}

	private static UUID userIdOf(String accessToken) {
		String payload = new String(java.util.Base64.getUrlDecoder().decode(accessToken.split("\\.")[1]));
		return UUID.fromString(JsonPath.read(payload, "$.sub"));
	}

}
