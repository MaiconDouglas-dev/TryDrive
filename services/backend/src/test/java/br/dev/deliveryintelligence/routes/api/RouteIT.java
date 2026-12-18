package br.dev.deliveryintelligence.routes.api;

import static br.dev.deliveryintelligence.TestUsers.bearer;
import static org.assertj.core.api.Assertions.assertThat;
import static org.hamcrest.Matchers.contains;
import static org.hamcrest.Matchers.hasSize;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.time.Instant;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.Callable;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;

import com.jayway.jsonpath.JsonPath;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

import tools.jackson.databind.json.JsonMapper;

import br.dev.deliveryintelligence.TestUsers;
import br.dev.deliveryintelligence.TestcontainersConfiguration;

@SpringBootTest(properties = "di.identity.rate-limit.requests-per-ip=100000")
@AutoConfigureMockMvc
@Import(TestcontainersConfiguration.class)
class RouteIT {

	static final String LIST = """
			#BR111111111BR Rua das Palmeiras, 100 - Apto 11 - Centro, Campinas - SP, 13010-000
			#BR222222222BR R. das Palmeiras, 100 - Apto 52 - Centro, Campinas - SP, 13010-000
			#BR333333333BR Rua das Palmeiras, nº 100, Apto 103, Centro, Campinas/SP, CEP 13010-000
			#BR444444444BR Rua São Bento, 20, Centro, Campinas - SP, 13010-200
			#BR555555555BR Av. Brasil, 900, Jardim América, Campinas - SP, 13010-300
			""";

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

	@Test
	void requiresAuthentication() throws Exception {
		mvc.perform(get("/api/v1/routes")).andExpect(status().isUnauthorized());
		mvc.perform(post("/api/v1/parcels/" + UUID.randomUUID() + "/transitions")).andExpect(status().isUnauthorized());
	}

	@Test
	void createRouteWithDefaultsAndList() throws Exception {
		send(token, post("/api/v1/routes"), Map.of("serviceDate", "2026-12-14",
				"start", Map.of("lat", -22.9056, "lng", -47.0608, "label", "Casa")))
			.andExpect(status().isCreated())
			.andExpect(jsonPath("$.name").value("Rota 14/12/2026"))
			.andExpect(jsonPath("$.endMode").value("RETURN_TO_START"))
			.andExpect(jsonPath("$.start.label").value("Casa"))
			.andExpect(jsonPath("$.status").value("PLANNING"))
			.andExpect(jsonPath("$.stops", hasSize(0)));
		mvc.perform(get("/api/v1/routes?from=2026-12-01&to=2026-12-31").header("Authorization", bearer(token)))
			.andExpect(jsonPath("$", hasSize(1)))
			.andExpect(jsonPath("$[0].status").value("PLANNING"))
			.andExpect(jsonPath("$[0].progress.stops").value(0));
		send(token, post("/api/v1/routes"), Map.of("serviceDate", "2026-12-14", "endMode", "FIXED_END"))
			.andExpect(status().isBadRequest())
			.andExpect(jsonPath("$.field").value("end"));
	}

	@Test
	void vehicleMustBelongToTheUser() throws Exception {
		String other = TestUsers.newUserToken(mvc);
		String foreignVehicle = JsonPath.read(send(other, post("/api/v1/vehicles"),
				Map.of("type", "CAR", "name", "Carro", "fuelType", "FLEX")).andReturn().getResponse().getContentAsString(), "$.id");
		send(token, post("/api/v1/routes"), Map.of("serviceDate", "2026-12-14", "vehicleId", foreignVehicle))
			.andExpect(status().isBadRequest())
			.andExpect(jsonPath("$.field").value("vehicleId"));
		String mine = JsonPath.read(send(token, post("/api/v1/vehicles"),
				Map.of("type", "MOTORCYCLE", "name", "Moto", "fuelType", "FLEX")).andReturn().getResponse().getContentAsString(), "$.id");
		send(token, post("/api/v1/routes"), Map.of("serviceDate", "2026-12-14", "vehicleId", mine))
			.andExpect(status().isCreated())
			.andExpect(jsonPath("$.vehicleId").value(mine));
	}

	/** US-404: 3 encomendas no mesmo prédio ⇒ 1 parada com 3 encomendas; nada descartado. */
	@Test
	void committingAnImportCreatesStopsParcelsAndTheFirstVersion() throws Exception {
		String route = newRoute(token);
		String batch = newBatch(token, LIST);
		commit(token, route, batch)
			.andExpect(status().isOk())
			.andExpect(jsonPath("$.stopsCreated").value(3))
			.andExpect(jsonPath("$.parcelsCreated").value(5))
			.andExpect(jsonPath("$.route.currentVersion.number").value(1))
			.andExpect(jsonPath("$.route.currentVersion.kind").value("IMPORT"))
			.andExpect(jsonPath("$.route.currentVersion.quality").value("MANUAL"))
			.andExpect(jsonPath("$.route.stops[0].seq").value(1))
			.andExpect(jsonPath("$.route.stops[0].parcels", hasSize(3)))
			.andExpect(jsonPath("$.route.stops[0].parcels[*].complement", contains("Apto 11", "Apto 52", "Apto 103")))
			.andExpect(jsonPath("$.route.stops[0].address.postalCode").value("13010000"))
			.andExpect(jsonPath("$.route.progress.parcels").value(5))
			.andExpect(jsonPath("$.route.nextStopId").isNotEmpty());
		// A lista traz o mesmo progresso da rota (a Home não abre cada rota).
		mvc.perform(get("/api/v1/routes?from=2026-12-14&to=2026-12-14").header("Authorization", bearer(token)))
			.andExpect(jsonPath("$[0].progress.stops").value(3))
			.andExpect(jsonPath("$[0].progress.parcels").value(5))
			.andExpect(jsonPath("$[0].progress.open").value(5))
			.andExpect(jsonPath("$[0].status").value("PLANNING"));

		mvc.perform(get("/api/v1/imports/" + batch).header("Authorization", bearer(token)))
			.andExpect(jsonPath("$.committedRouteId").value(route))
			.andExpect(jsonPath("$.readyToCommit").value(false));
		commit(token, route, batch).andExpect(status().isConflict())
			.andExpect(jsonPath("$.code").value("IMPORT_ALREADY_COMMITTED"));
		send(token, put("/api/v1/imports/" + batch + "/lines/1"), Map.of("resolution", "IGNORED"))
			.andExpect(status().isConflict());
	}

	@Test
	void secondImportMergesIntoExistingStopsAndAppendsNewOnes() throws Exception {
		String route = newRoute(token);
		commit(token, route, newBatch(token, LIST)).andExpect(status().isOk());
		String second = newBatch(token, """
				#BR666666666BR Rua das Palmeiras, 100 - Apto 201 - Centro, Campinas - SP, 13010-000
				#BR777777777BR Rua Nova, 5, Centro, Campinas - SP, 13010-400
				#BR111111111BR Rua Nova, 7, Centro, Campinas - SP, 13010-400
				""");
		// A linha 3 traz uma encomenda que já está na rota: sem decisão explícita, nada é gravado.
		commit(token, route, second).andExpect(status().isConflict())
			.andExpect(jsonPath("$.code").value("PARCEL_ALREADY_IN_ROUTE"))
			.andExpect(jsonPath("$.lineNos[0]").value(3));
		mvc.perform(post("/api/v1/routes/" + route + "/imports/" + second + "/commit?onDuplicateParcel=SKIP")
			.header("Authorization", bearer(token)))
			.andExpect(jsonPath("$.stopsCreated").value(1))
			.andExpect(jsonPath("$.mergedIntoExistingStops").value(1))
			.andExpect(jsonPath("$.skippedDuplicateLineNos[0]").value(3))
			.andExpect(jsonPath("$.route.stops", hasSize(4)))
			.andExpect(jsonPath("$.route.stops[0].parcels", hasSize(4)))
			.andExpect(jsonPath("$.route.currentVersion.number").value(2));
	}

	@Test
	void unreviewedImportCannotBeCommitted() throws Exception {
		String route = newRoute(token);
		String batch = newBatch(token, "Av. Brasil, Jardim América, Campinas - SP, 13010-300");
		commit(token, route, batch).andExpect(status().isConflict())
			.andExpect(jsonPath("$.code").value("IMPORT_NOT_READY"));
		mvc.perform(get("/api/v1/routes/" + route).header("Authorization", bearer(token)))
			.andExpect(jsonPath("$.stops", hasSize(0)));
	}

	/** US-502: ordem manual gera versão; travas e paradas visitadas são respeitadas. */
	@Test
	void manualReorderCreatesVersionsAndRespectsLocks() throws Exception {
		String route = newRoute(token);
		String body = commit(token, route, newBatch(token, LIST)).andReturn().getResponse().getContentAsString();
		List<String> ids = JsonPath.read(body, "$.route.stops[*].id");

		send(token, put("/api/v1/routes/" + route + "/sequence"), Map.of("stopIds", List.of(ids.get(2), ids.get(0), ids.get(1))))
			.andExpect(status().isOk())
			.andExpect(jsonPath("$.currentVersion.number").value(2))
			.andExpect(jsonPath("$.currentVersion.kind").value("MANUAL"))
			.andExpect(jsonPath("$.stops[*].id", contains(ids.get(2), ids.get(0), ids.get(1))));

		send(token, put("/api/v1/routes/" + route + "/stops/" + ids.get(2)),
				Map.of("priority", "URGENT", "locked", true, "windowStart", "08:00", "windowEnd", "10:00", "notes", "Portão azul"))
			.andExpect(status().isOk())
			.andExpect(jsonPath("$.stops[0].locked").value(true))
			.andExpect(jsonPath("$.stops[0].priority").value("URGENT"))
			.andExpect(jsonPath("$.stops[0].windowStart").value("08:00:00"));

		send(token, put("/api/v1/routes/" + route + "/sequence"), Map.of("stopIds", List.of(ids.get(0), ids.get(2), ids.get(1))))
			.andExpect(status().isConflict())
			.andExpect(jsonPath("$.code").value("LOCKED_POSITION_VIOLATED"));
		send(token, put("/api/v1/routes/" + route + "/sequence"), Map.of("stopIds", List.of(ids.get(0), ids.get(1))))
			.andExpect(status().isBadRequest())
			.andExpect(jsonPath("$.field").value("stopIds"));

		mvc.perform(get("/api/v1/routes/" + route + "/versions").header("Authorization", bearer(token)))
			.andExpect(jsonPath("$[*].number", contains(2, 1)))
			.andExpect(jsonPath("$[*].kind", contains("MANUAL", "IMPORT")));
	}

	/** US-503: fluxo de execução, motivo obrigatório, transição inválida 409 e evento com horário do dispositivo. */
	@Test
	void parcelLifecycleWithEventsAndInvalidTransitions() throws Exception {
		String route = newRoute(token);
		String body = commit(token, route, newBatch(token, LIST)).andReturn().getResponse().getContentAsString();
		String parcel = JsonPath.read(body, "$.route.stops[1].parcels[0].id");

		transition(token, parcel, Map.of("to", "DELIVERED"), null)
			.andExpect(status().isConflict())
			.andExpect(jsonPath("$.code").value("INVALID_TRANSITION"));
		transition(token, parcel, Map.of("to", "EN_ROUTE"), null).andExpect(status().isOk())
			.andExpect(jsonPath("$.event.from").value("PENDING"));
		transition(token, parcel, Map.of("to", "AT_STOP"), null).andExpect(status().isOk());
		transition(token, parcel, Map.of("to", "FAILED"), null)
			.andExpect(status().isBadRequest())
			.andExpect(jsonPath("$.field").value("reason"));
		String deviceTime = Instant.now().minusSeconds(3600).toString();
		transition(token, parcel, Map.of("to", "FAILED", "reason", "RECIPIENT_ABSENT", "deviceTime", deviceTime,
				"location", Map.of("lat", -22.9, "lng", -47.06)), null)
			.andExpect(status().isOk())
			.andExpect(jsonPath("$.parcel.status").value("FAILED"))
			.andExpect(jsonPath("$.parcel.failureReason").value("RECIPIENT_ABSENT"))
			.andExpect(jsonPath("$.event.deviceTime").value(deviceTime))
			.andExpect(jsonPath("$.replayed").value(false));

		mvc.perform(get("/api/v1/routes/" + route).header("Authorization", bearer(token)))
			.andExpect(jsonPath("$.status").value("IN_PROGRESS"))
			.andExpect(jsonPath("$.progress.failed").value(1))
			.andExpect(jsonPath("$.stops[1].status").value("PARTIAL"));
		Integer events = jdbc.queryForObject("select count(*) from delivery_event where parcel_id = ?::uuid", Integer.class, parcel);
		assertThat(events).isEqualTo(3);
		transition(token, parcel, Map.of("to", "DELIVERED"), null).andExpect(status().isConflict());
		transition(token, parcel, Map.of("to", "PENDING", "deviceTime", Instant.now().plusSeconds(3600).toString()), null)
			.andExpect(status().isBadRequest())
			.andExpect(jsonPath("$.field").value("deviceTime"));
	}

	/** Ação offline reenviada com a mesma chave não duplica a transição. */
	@Test
	void idempotencyKeyReplaysInsteadOfDuplicating() throws Exception {
		String route = newRoute(token);
		String body = commit(token, route, newBatch(token, LIST)).andReturn().getResponse().getContentAsString();
		String parcel = JsonPath.read(body, "$.route.stops[0].parcels[0].id");
		String other = JsonPath.read(body, "$.route.stops[0].parcels[1].id");
		String key = "offline-" + UUID.randomUUID();

		String first = transition(token, parcel, Map.of("to", "EN_ROUTE"), key)
			.andExpect(jsonPath("$.replayed").value(false)).andReturn().getResponse().getContentAsString();
		transition(token, parcel, Map.of("to", "EN_ROUTE"), key)
			.andExpect(status().isOk())
			.andExpect(jsonPath("$.replayed").value(true))
			.andExpect(jsonPath("$.event.id").value((String) JsonPath.read(first, "$.event.id")))
			.andExpect(jsonPath("$.parcel.status").value("EN_ROUTE"));
		transition(token, other, Map.of("to", "EN_ROUTE"), key)
			.andExpect(status().isConflict())
			.andExpect(jsonPath("$.code").value("IDEMPOTENCY_KEY_REUSED"));
		transition(token, parcel, Map.of("to", "AT_STOP"), "curta").andExpect(status().isBadRequest());

		Integer events = jdbc.queryForObject("select count(*) from delivery_event where parcel_id = ?::uuid", Integer.class, parcel);
		assertThat(events).isEqualTo(1);
	}

	/**
	 * CTO REVIEW 011-R1, item 1: a chave identifica a intenção de criar. Repetir devolve a mesma rota (a resposta pode
	 * ter se perdido); outro pedido com a mesma chave é recusado; a chave é do usuário; rota arquivada não volta.
	 */
	@Test
	void routeCreationKeyReplaysTheSameRoute() throws Exception {
		String key = "create-" + UUID.randomUUID();
		String first = createWithKey(token, "2026-12-14", key).andExpect(status().isCreated())
			.andReturn().getResponse().getContentAsString();
		String id = JsonPath.read(first, "$.id");
		createWithKey(token, "2026-12-14", key)
			.andExpect(status().isCreated())
			.andExpect(jsonPath("$.id").value(id))
			.andExpect(jsonPath("$.name").value("Rota 14/12/2026"));
		createWithKey(token, "2026-12-15", key)
			.andExpect(status().isConflict())
			.andExpect(jsonPath("$.code").value("IDEMPOTENCY_KEY_REUSED"));
		createWithKey(token, "2026-12-14", "curta").andExpect(status().isBadRequest())
			.andExpect(jsonPath("$.field").value("Idempotency-Key"));
		assertThat(routesWithKey(key)).isEqualTo(1);

		// A mesma chave em outra conta é outra intenção (isolamento por usuário).
		String intruder = TestUsers.newUserToken(mvc);
		String theirs = JsonPath.read(createWithKey(intruder, "2026-12-14", key).andExpect(status().isCreated())
			.andReturn().getResponse().getContentAsString(), "$.id");
		assertThat(theirs).isNotEqualTo(id);
		assertThat(routesWithKey(key)).isEqualTo(2);

		// Sem chave, cada pedido cria uma rota (clientes antigos continuam iguais).
		assertThat(newRoute(token)).isNotEqualTo(newRoute(token));

		mvc.perform(delete("/api/v1/routes/" + id).header("Authorization", bearer(token))).andExpect(status().isNoContent());
		createWithKey(token, "2026-12-14", key).andExpect(status().isNotFound());
		assertThat(routesWithKey(key)).isEqualTo(2);
	}

	/** Tentativas simultâneas com a mesma chave: uma rota só, e todas recebem a mesma. */
	@Test
	void concurrentCreationsWithTheSameKeyCreateOneRoute() throws Exception {
		String key = "race-" + UUID.randomUUID();
		int attempts = 8;
		CountDownLatch start = new CountDownLatch(1);
		ExecutorService pool = Executors.newFixedThreadPool(attempts);
		try {
			Callable<String> create = () -> {
				start.await();
				var response = createWithKey(token, "2026-12-14", key).andReturn().getResponse();
				assertThat(response.getStatus()).isEqualTo(201);
				return JsonPath.read(response.getContentAsString(), "$.id");
			};
			List<Future<String>> results = new java.util.ArrayList<>();
			for (int i = 0; i < attempts; i++) {
				results.add(pool.submit(create));
			}
			start.countDown();
			java.util.Set<String> ids = new java.util.HashSet<>();
			for (Future<String> result : results) {
				ids.add(result.get());
			}
			assertThat(ids).hasSize(1);
		}
		finally {
			pool.shutdownNow();
		}
		assertThat(routesWithKey(key)).isEqualTo(1);
	}

	/**
	 * CTO REVIEW 012, A2: lote sem encomenda ativa (todas as linhas tiradas, uma por vez) não fica pronto e o commit é
	 * recusado sem marcar o lote como usado. Lote válido segue igual.
	 */
	@Test
	void batchWithoutActiveLinesIsNeverCommitted() throws Exception {
		String route = newRoute(token);
		String single = newBatch(token, "#BR777777777BR Rua São Bento, 20, Centro, Campinas - SP, 13010-200");
		resolveLine(single, 1, "IGNORED")
			.andExpect(jsonPath("$.readyToCommit").value(false))
			.andExpect(jsonPath("$.blockers", contains("NO_ACTIVE_LINES")))
			.andExpect(jsonPath("$.stats.stops").value(0));
		commit(token, route, single)
			.andExpect(status().isConflict())
			.andExpect(jsonPath("$.code").value("IMPORT_NOT_READY"))
			.andExpect(jsonPath("$.blockers", contains("NO_ACTIVE_LINES")));
		mvc.perform(get("/api/v1/imports/" + single).header("Authorization", bearer(token)))
			.andExpect(jsonPath("$.committedRouteId").doesNotExist());

		String all = newBatch(token, LIST);
		for (int lineNo = 1; lineNo <= 5; lineNo++) {
			resolveLine(all, lineNo, "IGNORED").andExpect(status().isOk());
		}
		commit(token, route, all).andExpect(status().isConflict());
		Integer committed = jdbc.queryForObject("select count(*) from import_batch where committed_route_id is not null and id in (?::uuid, ?::uuid)", Integer.class, single, all);
		assertThat(committed).isZero();

		// Lote válido continua sendo associado normalmente.
		commit(token, route, newBatch(token, LIST)).andExpect(status().isOk());
	}

	@Test
	void archivedRouteDisappears() throws Exception {
		String route = newRoute(token);
		String body = commit(token, route, newBatch(token, LIST)).andReturn().getResponse().getContentAsString();
		String parcel = JsonPath.read(body, "$.route.stops[0].parcels[0].id");
		mvc.perform(delete("/api/v1/routes/" + route).header("Authorization", bearer(token))).andExpect(status().isNoContent());
		mvc.perform(get("/api/v1/routes/" + route).header("Authorization", bearer(token))).andExpect(status().isNotFound());
		transition(token, parcel, Map.of("to", "EN_ROUTE"), null).andExpect(status().isNotFound());
	}

	/** BOLA: nenhuma operação atravessa usuários, e a resposta é igual à de um id inexistente. */
	@Test
	void anotherUserCannotTouchRoutesBatchesOrParcels() throws Exception {
		String route = newRoute(token);
		String body = commit(token, route, newBatch(token, LIST)).andReturn().getResponse().getContentAsString();
		String stop = JsonPath.read(body, "$.route.stops[0].id");
		String parcel = JsonPath.read(body, "$.route.stops[0].parcels[0].id");
		String intruder = TestUsers.newUserToken(mvc);
		String intruderRoute = newRoute(intruder);
		String myOpenBatch = newBatch(token, LIST);

		mvc.perform(get("/api/v1/routes/" + route).header("Authorization", bearer(intruder)))
			.andExpect(status().isNotFound()).andExpect(jsonPath("$.code").value("NOT_FOUND"));
		send(intruder, put("/api/v1/routes/" + route), Map.of("serviceDate", "2026-12-20")).andExpect(status().isNotFound());
		send(intruder, put("/api/v1/routes/" + route + "/sequence"), Map.of("stopIds", List.of(stop))).andExpect(status().isNotFound());
		send(intruder, put("/api/v1/routes/" + route + "/stops/" + stop), Map.of("locked", true)).andExpect(status().isNotFound());
		mvc.perform(get("/api/v1/routes/" + route + "/versions").header("Authorization", bearer(intruder))).andExpect(status().isNotFound());
		mvc.perform(delete("/api/v1/routes/" + route).header("Authorization", bearer(intruder))).andExpect(status().isNotFound());
		transition(intruder, parcel, Map.of("to", "EN_ROUTE"), null).andExpect(status().isNotFound());
		// Lote alheio na própria rota, e lote próprio em rota alheia.
		commit(intruder, intruderRoute, myOpenBatch).andExpect(status().isNotFound());
		commit(token, intruderRoute, myOpenBatch).andExpect(status().isNotFound());
		mvc.perform(get("/api/v1/routes").header("Authorization", bearer(intruder)))
			.andExpect(jsonPath("$[*].id", contains(intruderRoute)));

		mvc.perform(get("/api/v1/routes/" + route).header("Authorization", bearer(token)))
			.andExpect(jsonPath("$.status").value("PLANNING"))
			.andExpect(jsonPath("$.stops[0].locked").value(false));
	}

	private String newRoute(String accessToken) throws Exception {
		return JsonPath.read(send(accessToken, post("/api/v1/routes"), Map.of("serviceDate", "2026-12-14"))
			.andExpect(status().isCreated()).andReturn().getResponse().getContentAsString(), "$.id");
	}

	private ResultActions resolveLine(String batch, int lineNo, String resolution) throws Exception {
		return send(token, put("/api/v1/imports/" + batch + "/lines/" + lineNo), Map.of("resolution", resolution));
	}

	private ResultActions createWithKey(String accessToken, String day, String key) throws Exception {
		return send(accessToken, post("/api/v1/routes").header("Idempotency-Key", key), Map.of("serviceDate", day));
	}

	private int routesWithKey(String key) {
		return jdbc.queryForObject("select count(*) from route where idempotency_key = ?", Integer.class, key);
	}

	private String newBatch(String accessToken, String text) throws Exception {
		return JsonPath.read(send(accessToken, post("/api/v1/imports"), Map.of("source", "PASTE", "text", text))
			.andExpect(status().isCreated()).andReturn().getResponse().getContentAsString(), "$.id");
	}

	private ResultActions commit(String accessToken, String route, String batch) throws Exception {
		return mvc.perform(post("/api/v1/routes/" + route + "/imports/" + batch + "/commit")
			.header("Authorization", bearer(accessToken)));
	}

	private ResultActions transition(String accessToken, String parcel, Map<String, Object> body, String key) throws Exception {
		MockHttpServletRequestBuilder request = post("/api/v1/parcels/" + parcel + "/transitions");
		if (key != null) {
			request.header("Idempotency-Key", key);
		}
		return send(accessToken, request, body);
	}

	private ResultActions send(String accessToken, MockHttpServletRequestBuilder request, Map<String, ?> body) throws Exception {
		return mvc.perform(request.header("Authorization", bearer(accessToken)).contentType(MediaType.APPLICATION_JSON)
			.content(json.writeValueAsString(body)));
	}

}
