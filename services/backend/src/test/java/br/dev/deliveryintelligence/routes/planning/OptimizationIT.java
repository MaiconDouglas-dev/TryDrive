package br.dev.deliveryintelligence.routes.planning;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.concurrent.ConcurrentLinkedQueue;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;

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

import com.jayway.jsonpath.JsonPath;

import br.dev.deliveryintelligence.TestCommits;
import br.dev.deliveryintelligence.FakeRoutingConfiguration;
import br.dev.deliveryintelligence.FakeRoutingConfiguration.Control;
import br.dev.deliveryintelligence.TestUsers;
import br.dev.deliveryintelligence.TestcontainersConfiguration;
import br.dev.deliveryintelligence.geocoding.application.ImportGeocodingWorker;

/**
 * Ciclos 2.5.4–2.5.5 (CTO REVIEW 005, Missões 5–9): API assíncrona com fila PostgreSQL, limites, idempotência,
 * cancelamento, recuperação, obsolescência, reotimização com histórico real e versões imutáveis. Motor viário DUBLÊ
 * (o CI não tem OSRM) e base geográfica fictícia; o fluxo com OSRM real é medido no benchmark ponta a ponta.
 */
@SpringBootTest(properties = { "di.imports.location.required=true", "di.identity.rate-limit.requests-per-ip=100000",
		"di.optimization.max-attempts=2" })
@AutoConfigureMockMvc
@Import({ TestcontainersConfiguration.class, FakeRoutingConfiguration.class })
class OptimizationIT {

	/** Rua fictícia com números 1..N espalhados por ~2 km em Campinas (sem endereço real). */
	static final String STREET = "Rua Teste Otimizacao Ficticia";

	@Autowired
	MockMvc mvc;

	@Autowired
	JdbcTemplate jdbc;

	@Autowired
	ImportGeocodingWorker geocoding;

	@Autowired
	OptimizationWorker worker;

	String token;

	@BeforeEach
	void setUp() throws Exception {
		Control.reset();
		jdbc.update("DELETE FROM optimization_run");
		loadStreet(jdbc, 220);
		token = TestUsers.newUserToken(mvc);
	}

	static void loadStreet(JdbcTemplate jdbc, int n) {
		jdbc.update("DELETE FROM geo.cnefe_street");
		jdbc.update("DELETE FROM geo.coverage_municipality");
		jdbc.update("DELETE FROM geo.cnefe_load");
		jdbc.update("INSERT INTO geo.cnefe_load (source_file, sha256, municipio, rows_read) VALUES ('t.zip', repeat('c', 64), 3509502, 1)");
		jdbc.update("INSERT INTO geo.coverage_municipality VALUES (3509502, 'CAMPINAS', 'SP')");
		Long street = jdbc.queryForObject("""
				INSERT INTO geo.cnefe_street (municipio, tipo, titulo, nome, full_key, name_key, addresses)
				VALUES (3509502, 'RUA', '', 'TESTE OTIMIZACAO FICTICIA', 'RUA TESTE OTIMIZACAO FICTICIA',
				        'TESTE OTIMIZACAO FICTICIA', ?) RETURNING id""", Long.class, n);
		java.util.Random r = new java.util.Random(7);
		for (int i = 1; i <= n; i++) {
			double lat = -22.90 + r.nextDouble() * 0.02;
			double lng = -47.07 + r.nextDouble() * 0.02;
			jdbc.update("""
					INSERT INTO geo.cnefe_building (street_id, numero, modificador, cluster, cep, localidade, units,
					                                nv_best, spread_m, geom)
					VALUES (?, ?, '', 0, '13000050', 'CENTRO', 1, 1, 0, ST_SetSRID(ST_MakePoint(?, ?), 4326)::geography)""",
					street, i, lng, lat);
		}
	}

	ResultActions call(String tk, String method, String path, String body, String idempotencyKey) throws Exception {
		var req = switch (method) {
			case "POST" -> post(path);
			case "PUT" -> put(path);
			case "DELETE" -> delete(path);
			default -> get(path);
		};
		req.header("Authorization", "Bearer " + tk);
		if (idempotencyKey != null) {
			req.header("Idempotency-Key", idempotencyKey);
		}
		if (body != null) {
			req.contentType(MediaType.APPLICATION_JSON).content(body);
		}
		return mvc.perform(req);
	}

	String body(ResultActions r) throws Exception {
		return r.andReturn().getResponse().getContentAsString();
	}

	/** Rota com partida e N paradas já geocodificadas e com commit. Devolve o id da rota. */
	String routeWithStops(String tk, int n, String endMode) throws Exception {
		String route = JsonPath.read(body(call(tk, "POST", "/api/v1/routes", """
				{"serviceDate":"2026-12-20","start":{"lat":-22.905,"lng":-47.065,"label":"Base"},"endMode":"%s"}"""
			.formatted(endMode), null).andExpect(status().isCreated())), "$.id");
		List<String> lines = new ArrayList<>();
		for (int i = 1; i <= n; i++) {
			lines.add("#PKG%04d %s, %d, Centro, Campinas - SP, 13000-050".formatted(i, STREET, i));
		}
		String batch = JsonPath.read(body(call(tk, "POST", "/api/v1/imports",
				"{\"source\":\"PASTE\",\"text\":\"" + String.join("\\n", lines) + "\"}", null).andExpect(status().isCreated())),
				"$.id");
		geocoding.drain();
		TestCommits.commit(mvc, tk, route, batch).andExpect(status().isOk());
		return route;
	}

	String optimize(String tk, String route, String body) throws Exception {
		return JsonPath.read(body(call(tk, "POST", "/api/v1/routes/" + route + "/optimizations", body, null)
			.andExpect(status().isAccepted())), "$.id");
	}

	String run(String tk, String route, String id) throws Exception {
		return body(call(tk, "GET", "/api/v1/routes/" + route + "/optimizations/" + id, null, null).andExpect(status().isOk()));
	}

	@Test
	void fullFlowProposesValidatesAndAppliesAnImmutableVersion() throws Exception {
		String route = routeWithStops(token, 10, "RETURN_TO_START");
		String created = body(call(token, "POST", "/api/v1/routes/" + route + "/optimizations", "{\"objective\":\"DURATION\"}", null)
			.andExpect(status().isAccepted())
			.andExpect(header().exists("Location"))
			.andExpect(jsonPath("$.status").value("QUEUED")));
		String id = JsonPath.read(created, "$.id");
		assertThat(worker.processNext()).isTrue();
		String done = run(token, route, id);
		assertThat(JsonPath.<String>read(done, "$.status")).isEqualTo("SUCCEEDED");
		assertThat(JsonPath.<String>read(done, "$.proposal.quality")).isIn("FEASIBLE_APPROXIMATE", "OPTIMAL");
		List<String> seq = JsonPath.read(done, "$.proposal.sequence");
		assertThat(seq).hasSize(10).doesNotHaveDuplicates();
		assertThat(JsonPath.<List<String>>read(done, "$.proposal.explanation.disclaimers"))
			.contains("DURATIONS_ARE_ESTIMATES_WITHOUT_LIVE_TRAFFIC");
		assertThat(JsonPath.<Object>read(done, "$.proposal.explanation.physicalSavings")).isNotNull();
		assertThat(JsonPath.<List<?>>read(done, "$.proposal.baselines")).hasSize(3);
		assertThat(JsonPath.<Integer>read(done, "$.proposal.timings.totalMs")).isNotNull();

		String applied = body(call(token, "POST", "/api/v1/routes/" + route + "/optimizations/" + id + "/apply", null, null)
			.andExpect(status().isOk()));
		assertThat(JsonPath.<String>read(applied, "$.currentVersion.kind")).isEqualTo("OPTIMIZED");
		assertThat(JsonPath.<List<String>>read(applied, "$.stops[*].id")).containsExactlyElementsOf(seq);
		assertThat(JsonPath.<Integer>read(applied, "$.progress.parcels")).isEqualTo(10);
		String versions = body(call(token, "GET", "/api/v1/routes/" + route + "/versions", null, null));
		assertThat(JsonPath.<List<String>>read(versions, "$[*].kind")).containsExactly("OPTIMIZED", "IMPORT");
		call(token, "POST", "/api/v1/routes/" + route + "/optimizations/" + id + "/apply", null, null)
			.andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("OPTIMIZATION_ALREADY_APPLIED"));
		Integer stored = jdbc.queryForObject("SELECT count(*) FROM route_version WHERE optimization_run_id = CAST(? AS uuid)"
				+ " AND details IS NOT NULL AND distance_m IS NOT NULL", Integer.class, id);
		assertThat(stored).isEqualTo(1);
	}

	@Test
	void idempotencyKeyReturnsTheSameRunAndRejectsADifferentPayload() throws Exception {
		String route = routeWithStops(token, 5, "OPEN");
		String a = JsonPath.read(body(call(token, "POST", "/api/v1/routes/" + route + "/optimizations", "{}", "k-1")
			.andExpect(status().isAccepted())), "$.id");
		String b = JsonPath.read(body(call(token, "POST", "/api/v1/routes/" + route + "/optimizations", "{}", "k-1")
			.andExpect(status().isAccepted())), "$.id");
		assertThat(b).isEqualTo(a);
		call(token, "POST", "/api/v1/routes/" + route + "/optimizations", "{\"objective\":\"DISTANCE\"}", "k-1")
			.andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("IDEMPOTENCY_KEY_REUSED"));
	}

	@Test
	void oneActiveOptimizationPerUserAndPlanDailyLimit() throws Exception {
		String r1 = routeWithStops(token, 3, "OPEN");
		String r2 = routeWithStops(token, 3, "OPEN");
		optimize(token, r1, "{}");
		call(token, "POST", "/api/v1/routes/" + r2 + "/optimizations", "{}", null)
			.andExpect(status().isTooManyRequests())
			.andExpect(jsonPath("$.code").value("OPTIMIZATION_ACTIVE_LIMIT"))
			.andExpect(header().exists("Retry-After"));
		worker.processNext();
		jdbc.update("UPDATE plan_entitlement SET value_int = 1 WHERE plan_code = 'FREE' AND key = 'optimization.daily_runs'");
		try {
			call(token, "POST", "/api/v1/routes/" + r2 + "/optimizations", "{}", null)
				.andExpect(status().isTooManyRequests())
				.andExpect(jsonPath("$.code").value("OPTIMIZATION_DAILY_LIMIT"));
		}
		finally {
			jdbc.update("UPDATE plan_entitlement SET value_int = 20 WHERE plan_code = 'FREE' AND key = 'optimization.daily_runs'");
		}
	}

	@Test
	void concurrentRequestsForTheSameRouteAcceptExactlyOne() throws Exception {
		String route = routeWithStops(token, 4, "OPEN");
		ConcurrentLinkedQueue<Integer> statuses = new ConcurrentLinkedQueue<>();
		CountDownLatch go = new CountDownLatch(1);
		try (ExecutorService pool = Executors.newFixedThreadPool(8)) {
			List<Future<?>> fs = new ArrayList<>();
			for (int i = 0; i < 8; i++) {
				fs.add(pool.submit(() -> {
					go.await();
					statuses.add(call(token, "POST", "/api/v1/routes/" + route + "/optimizations", "{}", null).andReturn()
						.getResponse().getStatus());
					return null;
				}));
			}
			go.countDown();
			for (var f : fs) {
				f.get();
			}
		}
		assertThat(statuses.stream().filter(s -> s == 202).count()).isEqualTo(1);
		assertThat(statuses).allMatch(s -> s == 202 || s == 409 || s == 429);
		assertThat(jdbc.queryForObject("SELECT count(*) FROM optimization_run", Integer.class)).isEqualTo(1);
	}

	@Test
	void concurrentWorkersNeverRunTheSameRequestTwice() throws Exception {
		List<String> ids = new ArrayList<>();
		for (int u = 0; u < 3; u++) {
			String tk = TestUsers.newUserToken(mvc);
			ids.add(optimize(tk, routeWithStops(tk, 4, "OPEN"), "{}"));
		}
		ConcurrentLinkedQueue<Boolean> claims = new ConcurrentLinkedQueue<>();
		try (ExecutorService pool = Executors.newFixedThreadPool(6)) {
			List<Future<?>> fs = new ArrayList<>();
			for (int i = 0; i < 6; i++) {
				fs.add(pool.submit(() -> claims.add(worker.processNext())));
			}
			for (var f : fs) {
				f.get();
			}
		}
		assertThat(claims.stream().filter(b -> b).count()).isEqualTo(3);
		assertThat(jdbc.queryForList("SELECT status FROM optimization_run", String.class)).containsOnly("SUCCEEDED");
		assertThat(jdbc.queryForObject("SELECT max(attempts) FROM optimization_run", Integer.class)).isEqualTo(1);
	}

	@Test
	void cancellingAQueuedOrRunningOptimizationDiscardsTheResult() throws Exception {
		String route = routeWithStops(token, 5, "OPEN");
		String queued = optimize(token, route, "{}");
		call(token, "DELETE", "/api/v1/routes/" + route + "/optimizations/" + queued, null, null)
			.andExpect(status().isOk()).andExpect(jsonPath("$.status").value("CANCELLED"));
		assertThat(worker.processNext()).isFalse();
		call(token, "DELETE", "/api/v1/routes/" + route + "/optimizations/" + queued, null, null)
			.andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("OPTIMIZATION_NOT_CANCELLABLE"));

		String running = optimize(token, route, "{}");
		Control.matrixDelayMs = 1500;
		try (ExecutorService pool = Executors.newSingleThreadExecutor()) {
			Future<Boolean> f = pool.submit(() -> worker.processNext());
			while (!"RUNNING".equals(JsonPath.read(run(token, route, running), "$.status"))) {
				Thread.sleep(20);
			}
			call(token, "DELETE", "/api/v1/routes/" + route + "/optimizations/" + running, null, null)
				.andExpect(status().isOk());
			assertThat(f.get()).isTrue();
		}
		String after = run(token, route, running);
		assertThat(JsonPath.<String>read(after, "$.status")).isEqualTo("CANCELLED");
		assertThat(JsonPath.<Object>read(after, "$.proposal")).isNull();
		call(token, "POST", "/api/v1/routes/" + route + "/optimizations/" + running + "/apply", null, null)
			.andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("OPTIMIZATION_NOT_APPLICABLE"));
	}

	@Test
	void routeChangedDuringProcessingMakesTheResultStale() throws Exception {
		String route = routeWithStops(token, 5, "OPEN");
		String r = body(call(token, "GET", "/api/v1/routes/" + route, null, null));
		String parcel = JsonPath.read(r, "$.stops[0].parcels[0].id");

		// mudou antes de o worker começar
		String before = optimize(token, route, "{}");
		call(token, "POST", "/api/v1/parcels/" + parcel + "/transitions", "{\"to\":\"EN_ROUTE\"}", null).andExpect(status().isOk());
		worker.processNext();
		assertThat(JsonPath.<String>read(run(token, route, before), "$.status")).isEqualTo("STALE");

		// mudou depois do resultado: aplicar é recusado e o resultado fica STALE
		String after = optimize(token, route, "{}");
		worker.processNext();
		assertThat(JsonPath.<String>read(run(token, route, after), "$.status")).isEqualTo("SUCCEEDED");
		call(token, "POST", "/api/v1/parcels/" + parcel + "/transitions", "{\"to\":\"AT_STOP\"}", null).andExpect(status().isOk());
		call(token, "POST", "/api/v1/routes/" + route + "/optimizations/" + after + "/apply", null, null)
			.andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("OPTIMIZATION_STALE"));
		assertThat(JsonPath.<String>read(run(token, route, after), "$.status")).isEqualTo("STALE");
	}

	long revisionOf(String tk, String route) throws Exception {
		return ((Number) JsonPath.read(body(call(tk, "GET", "/api/v1/routes/" + route, null, null)), "$.revision")).longValue();
	}

	String replaceRoute(String tk, String route, String plan) throws Exception {
		String r = body(call(tk, "GET", "/api/v1/routes/" + route, null, null));
		long version = ((Number) JsonPath.read(r, "$.version")).longValue();
		return body(call(tk, "PUT", "/api/v1/routes/" + route, plan.replace("}$", ",\"version\":" + version + "}"), null)
			.andExpect(status().isOk()));
	}

	static final String PLAN_A = "{\"serviceDate\":\"2026-12-20\",\"start\":{\"lat\":-22.905,\"lng\":-47.065,\"label\":\"Base\"},\"endMode\":\"RETURN_TO_START\"}$";

	static final String PLAN_NEW_START = "{\"serviceDate\":\"2026-12-20\",\"start\":{\"lat\":-22.910,\"lng\":-47.060,\"label\":\"Base\"},\"endMode\":\"RETURN_TO_START\"}$";

	static final String PLAN_OPEN = "{\"serviceDate\":\"2026-12-20\",\"start\":{\"lat\":-22.910,\"lng\":-47.060,\"label\":\"Base\"},\"endMode\":\"OPEN\"}$";

	static final String PLAN_FIXED = "{\"serviceDate\":\"2026-12-20\",\"start\":{\"lat\":-22.910,\"lng\":-47.060,\"label\":\"Base\"},\"endMode\":\"FIXED_END\",\"end\":{\"lat\":-22.900,\"lng\":-47.070,\"label\":\"Fim\"}}$";

	static final String PLAN_FIXED_MOVED = "{\"serviceDate\":\"2026-12-20\",\"start\":{\"lat\":-22.910,\"lng\":-47.060,\"label\":\"Base\"},\"endMode\":\"FIXED_END\",\"end\":{\"lat\":-22.898,\"lng\":-47.072,\"label\":\"Fim\"}}$";

	/** CTO REVIEW 006, Missão 1: origem, destino e modo de encerramento mudam a revisão e invalidam propostas. */
	@Test
	void routePlanChangesInvalidateProposalsAndResponsesCarryTheNewRevision() throws Exception {
		String route = routeWithStops(token, 5, "RETURN_TO_START");
		long r0 = revisionOf(token, route);

		// depois do resultado: mudar a ORIGEM torna a proposta obsoleta
		String after = optimize(token, route, "{}");
		worker.processNext();
		assertThat(JsonPath.<String>read(run(token, route, after), "$.status")).isEqualTo("SUCCEEDED");
		String changed = replaceRoute(token, route, PLAN_NEW_START);
		long r1 = ((Number) JsonPath.read(changed, "$.revision")).longValue();
		assertThat(r1).as("a resposta do PUT já traz a revisão nova").isGreaterThan(r0).isEqualTo(revisionOf(token, route));
		call(token, "POST", "/api/v1/routes/" + route + "/optimizations/" + after + "/apply", null, null)
			.andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("OPTIMIZATION_STALE"));

		// antes de o worker começar: mudar o MODO DE ENCERRAMENTO
		String before = optimize(token, route, "{}");
		replaceRoute(token, route, PLAN_OPEN);
		worker.processNext();
		assertThat(JsonPath.<String>read(run(token, route, before), "$.status")).isEqualTo("STALE");

		// destino fixo: mover o DESTINO invalida
		replaceRoute(token, route, PLAN_FIXED);
		String fixed = optimize(token, route, "{}");
		worker.processNext();
		assertThat(JsonPath.<String>read(run(token, route, fixed), "$.status")).isEqualTo("SUCCEEDED");
		replaceRoute(token, route, PLAN_FIXED_MOVED);
		call(token, "POST", "/api/v1/routes/" + route + "/optimizations/" + fixed + "/apply", null, null)
			.andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("OPTIMIZATION_STALE"));

		// aprovação dada sobre uma revisão anterior à mudança do plano não vale
		String stop = JsonPath.read(body(call(token, "GET", "/api/v1/routes/" + route, null, null)), "$.stops[0].id");
		call(token, "POST", "/api/v1/routes/" + route + "/optimizations", """
				{"approvals":[{"stopId":"%s","constraint":"WINDOW_ALREADY_CLOSED","routeRevision":%d}]}"""
			.formatted(stop, r1), null).andExpect(status().isConflict())
			.andExpect(jsonPath("$.code").value("RELAXATION_OUTDATED"));

		// mudar só o rótulo não muda a otimização: não invalida
		long r2 = revisionOf(token, route);
		replaceRoute(token, route, PLAN_FIXED_MOVED.replace("\"Fim\"", "\"Fim novo\""));
		assertThat(revisionOf(token, route)).isEqualTo(r2);
	}

	@Test
	void routePlanChangedWhileTheWorkerRunsMakesTheResultStale() throws Exception {
		String route = routeWithStops(token, 5, "RETURN_TO_START");
		String id = optimize(token, route, "{}");
		Control.matrixDelayMs = 1500;
		Thread t = new Thread(() -> worker.processNext());
		t.start();
		for (int i = 0; i < 50 && !"RUNNING".equals(JsonPath.read(run(token, route, id), "$.status")); i++) {
			Thread.sleep(50);
		}
		replaceRoute(token, route, PLAN_NEW_START);
		t.join(30_000);
		assertThat(JsonPath.<String>read(run(token, route, id), "$.status")).isEqualTo("STALE");
	}

	@Test
	void everyPlanningResponseReturnsTheCurrentRevision() throws Exception {
		String route = routeWithStops(token, 3, "OPEN");
		String r = body(call(token, "GET", "/api/v1/routes/" + route, null, null));
		String stop = JsonPath.read(r, "$.stops[0].id");
		long stopVersion = ((Number) JsonPath.read(r, "$.stops[0].version")).longValue();
		String planned = body(call(token, "PUT", "/api/v1/routes/" + route + "/stops/" + stop,
				"{\"priority\":\"HIGH\",\"locked\":false,\"version\":" + stopVersion + "}", null).andExpect(status().isOk()));
		assertThat(((Number) JsonPath.read(planned, "$.revision")).longValue()).isEqualTo(revisionOf(token, route));
		List<String> ids = JsonPath.read(body(call(token, "GET", "/api/v1/routes/" + route, null, null)),
				"$.stops[*].id");
		List<String> reversed = new ArrayList<>(ids);
		java.util.Collections.reverse(reversed);
		long version = ((Number) JsonPath.read(body(call(token, "GET", "/api/v1/routes/" + route, null, null)), "$.version"))
			.longValue();
		String reordered = body(call(token, "PUT", "/api/v1/routes/" + route + "/sequence",
				"{\"stopIds\":" + new tools.jackson.databind.json.JsonMapper().writeValueAsString(reversed) + ",\"version\":"
						+ version + "}", null).andExpect(status().isOk()));
		assertThat(((Number) JsonPath.read(reordered, "$.revision")).longValue()).isEqualTo(revisionOf(token, route));
	}

	@Autowired
	OptimizationRunStore store;

	void grantPro(String tk) {
		String userId = JsonPath.read(new String(java.util.Base64.getUrlDecoder().decode(tk.split("\\.")[1]),
				java.nio.charset.StandardCharsets.UTF_8), "$.sub");
		jdbc.update("""
				INSERT INTO subscription (id, user_id, plan_code, status, starts_at, source, created_at, version)
				VALUES (gen_random_uuid(), CAST(? AS uuid), 'PRO', 'ACTIVE', now() - interval '1 day', 'MANUAL', now(), 0)""",
				userId);
	}

	/**
	 * CTO REVIEW 006, Missão 4: uma tentativa antiga da MESMA instância (pedido recuperado e reivindicado de novo) não
	 * grava resultado nem mantém o pedido vivo com heartbeat.
	 */
	@Test
	void oldAttemptOfTheSameInstanceIsFencedOut() throws Exception {
		String route = routeWithStops(token, 3, "OPEN");
		String id = optimize(token, route, "{}");
		var first = store.claimNext(OptimizationWorker.WORKER_ID, 10, java.time.Instant.now()).orElseThrow();
		jdbc.update("UPDATE optimization_run SET heartbeat_at = now() - interval '1 hour'");
		assertThat(worker.recover()).isEqualTo(1);
		var second = store.claimNext(OptimizationWorker.WORKER_ID, 10, java.time.Instant.now()).orElseThrow();
		assertThat(second.id()).isEqualTo(first.id());
		assertThat(second.attempts()).isEqualTo(first.attempts() + 1);

		jdbc.update("UPDATE optimization_run SET heartbeat_at = now() - interval '1 hour'");
		store.heartbeat(first.id(), OptimizationWorker.WORKER_ID, first.attempts(), java.time.Instant.now());
		assertThat(jdbc.queryForObject("SELECT heartbeat_at < now() - interval '30 minutes' FROM optimization_run",
				Boolean.class)).as("heartbeat da tentativa antiga não conta").isTrue();
		assertThat(store.finish(first.id(), OptimizationWorker.WORKER_ID, first.attempts(),
				OptimizationModel.Status.SUCCEEDED, null, null, java.time.Instant.now()))
			.as("tentativa antiga não grava").isFalse();
		assertThat(store.finish(second.id(), OptimizationWorker.WORKER_ID, second.attempts(),
				OptimizationModel.Status.FAILED, "TEST", null, java.time.Instant.now())).isTrue();
		assertThat(JsonPath.<String>read(run(token, route, id), "$.status")).isEqualTo("FAILED");
	}

	/** Cancelar durante o OR-Tools interrompe a busca (não consome CPU até o limite de tempo). */
	@Test
	void cancellingDuringTheSolverStopsTheSearchEarly() throws Exception {
		grantPro(token);
		String route = routeWithStops(token, 60, "RETURN_TO_START"); // limite de tempo do OR-Tools: 10 s
		String id = optimize(token, route, "{}");
		long t0 = System.nanoTime();
		Thread t = new Thread(() -> worker.processNext());
		t.start();
		Thread.sleep(1500); // matriz do dublê é instantânea: já está no OR-Tools
		call(token, "DELETE", "/api/v1/routes/" + route + "/optimizations/" + id, null, null).andExpect(status().isOk());
		t.join(30_000);
		long ms = (System.nanoTime() - t0) / 1_000_000;
		assertThat(JsonPath.<String>read(run(token, route, id), "$.status")).isEqualTo("CANCELLED");
		assertThat(ms).as("a busca parou logo depois do cancelamento").isLessThan(5_000);
	}

	/** Entradas inválidas respondem 4xx, nunca 500. */
	@Test
	void invalidOptimizationInputsAreRejectedWith4xx() throws Exception {
		String route = routeWithStops(token, 3, "OPEN");
		String path = "/api/v1/routes/" + route + "/optimizations";
		for (String bad : List.of(
				"{\"kind\":\"REOPTIMIZE\",\"currentPosition\":{\"lat\":999,\"lng\":-47.06}}",
				"{\"kind\":\"REOPTIMIZE\",\"currentPosition\":{\"lat\":-22.9,\"lng\":-470.0}}",
				"{\"kind\":\"TELEPORT\"}",
				"{\"objective\":\"COST\"}",
				"{\"departureTime\":\"25:99\"}",
				"{\"approvals\":[{\"stopId\":\"not-a-uuid\",\"constraint\":\"WINDOW_ALREADY_CLOSED\",\"routeRevision\":1}]}",
				"{\"approvals\":[{\"stopId\":\"01a27b9e-f6ed-754f-84d6-cda8ab28984d\",\"constraint\":\"NO_SUCH_CONSTRAINT\",\"routeRevision\":%d}]}"
					.formatted(revisionOf(token, route)),
				"{\"approvals\":[{}]}",
				"{not json")) {
			int code = call(token, "POST", path, bad, null).andReturn().getResponse().getStatus();
			assertThat(code).as(bad).isBetween(400, 499);
		}
	}

	/** Idempotência: a mesma chave depois de a rota mudar devolve o pedido original (que fica STALE), nunca outro. */
	@Test
	void sameIdempotencyKeyAfterTheRouteChangedReplaysTheOriginalRun() throws Exception {
		String route = routeWithStops(token, 3, "RETURN_TO_START");
		String first = JsonPath.read(body(call(token, "POST", "/api/v1/routes/" + route + "/optimizations", "{}", "key-0001")
			.andExpect(status().isAccepted())), "$.id");
		replaceRoute(token, route, PLAN_NEW_START);
		String again = JsonPath.read(body(call(token, "POST", "/api/v1/routes/" + route + "/optimizations", "{}", "key-0001")
			.andExpect(status().isAccepted())), "$.id");
		assertThat(again).isEqualTo(first);
		worker.processNext();
		assertThat(JsonPath.<String>read(run(token, route, first), "$.status")).isEqualTo("STALE");
		assertThat(jdbc.queryForObject("SELECT count(*) FROM optimization_run", Integer.class)).isEqualTo(1);
	}

	/**
	 * CTO REVIEW 007, Missão 3: o replay idêntico de um pedido COM aprovação, depois de a rota mudar, devolve o pedido
	 * original (que fica STALE) em vez de 409 RELAXATION_OUTDATED. A aprovação velha continua sem valer para um pedido
	 * novo, e a mesma chave com corpo diferente continua 409.
	 */
	@Test
	void replayOfAnAcceptedRequestWithApprovalsSurvivesARouteRevisionChange() throws Exception {
		String route = routeWithStops(token, 3, "RETURN_TO_START");
		String r = body(call(token, "GET", "/api/v1/routes/" + route, null, null));
		String stop = JsonPath.read(r, "$.stops[1].id");
		long version = ((Number) JsonPath.read(r, "$.stops[1].version")).longValue();
		call(token, "PUT", "/api/v1/routes/" + route + "/stops/" + stop,
				"{\"priority\":\"NORMAL\",\"locked\":false,\"windowStart\":\"06:00\",\"windowEnd\":\"07:00\",\"version\":" + version + "}",
				null).andExpect(status().isOk());
		long revision = ((Number) JsonPath.read(body(call(token, "GET", "/api/v1/routes/" + route, null, null)),
				"$.revision")).longValue();
		String approved = """
				{"departureTime":"08:00","approvals":[{"stopId":"%s","constraint":"WINDOW_ALREADY_CLOSED","routeRevision":%d}]}"""
			.formatted(stop, revision);
		String first = JsonPath.read(body(call(token, "POST", "/api/v1/routes/" + route + "/optimizations", approved,
				"key-approval-1").andExpect(status().isAccepted())), "$.id");

		replaceRoute(token, route, PLAN_NEW_START); // revisão muda

		String again = JsonPath.read(body(call(token, "POST", "/api/v1/routes/" + route + "/optimizations", approved,
				"key-approval-1").andExpect(status().isAccepted())), "$.id");
		assertThat(again).isEqualTo(first);
		call(token, "POST", "/api/v1/routes/" + route + "/optimizations",
				approved.replace("08:00", "09:00"), "key-approval-1").andExpect(status().isConflict())
			.andExpect(jsonPath("$.code").value("IDEMPOTENCY_KEY_REUSED"));
		call(token, "POST", "/api/v1/routes/" + route + "/optimizations", approved, "key-approval-2")
			.andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("RELAXATION_OUTDATED"));
		call(TestUsers.newUserToken(mvc), "POST", "/api/v1/routes/" + route + "/optimizations", approved, "key-approval-1")
			.andExpect(status().isNotFound());

		worker.processNext();
		assertThat(JsonPath.<String>read(run(token, route, first), "$.status")).isEqualTo("STALE");
		assertThat(jdbc.queryForObject("SELECT count(*) FROM optimization_run", Integer.class)).isEqualTo(1);
	}

	@Test
	void routingEngineFailureRetriesThenFails() throws Exception {
		String route = routeWithStops(token, 4, "OPEN");
		String id = optimize(token, route, "{}");
		Control.unavailable = true;
		worker.processNext();
		String first = run(token, route, id);
		assertThat(JsonPath.<String>read(first, "$.status")).isEqualTo("QUEUED");
		assertThat(JsonPath.<String>read(first, "$.errorCode")).isEqualTo("ROUTING_UNAVAILABLE");
		worker.processNext();
		String second = run(token, route, id);
		assertThat(JsonPath.<String>read(second, "$.status")).isEqualTo("FAILED"); // max-attempts=2
		assertThat(JsonPath.<Integer>read(second, "$.attempts")).isEqualTo(2);
	}

	@Test
	void crashedWorkerIsRecoveredAndRequestExpires() throws Exception {
		String route = routeWithStops(token, 4, "OPEN");
		String id = optimize(token, route, "{}");
		jdbc.update("""
				UPDATE optimization_run SET status = 'RUNNING', worker = 'dead', attempts = 1,
				       heartbeat_at = now() - interval '10 minutes' WHERE id = CAST(? AS uuid)""", id);
		assertThat(worker.recover()).isEqualTo(1);
		String recovered = run(token, route, id);
		assertThat(JsonPath.<String>read(recovered, "$.status")).isEqualTo("QUEUED");
		assertThat(JsonPath.<String>read(recovered, "$.errorCode")).isEqualTo("WORKER_LOST_RETRYING");
		jdbc.update("UPDATE optimization_run SET expires_at = now() - interval '1 second' WHERE id = CAST(? AS uuid)", id);
		worker.recover();
		String expired = run(token, route, id);
		assertThat(JsonPath.<String>read(expired, "$.status")).isEqualTo("FAILED");
		assertThat(JsonPath.<String>read(expired, "$.errorCode")).isEqualTo("EXPIRED");
	}

	@Test
	void lockedStopStaysInPlaceAndClosedHardWindowNeedsAConstraintSpecificApproval() throws Exception {
		String route = routeWithStops(token, 8, "RETURN_TO_START");
		String r = body(call(token, "GET", "/api/v1/routes/" + route, null, null));
		String second = JsonPath.read(r, "$.stops[1].id");
		long stopVersion = ((Number) JsonPath.read(r, "$.stops[1].version")).longValue();
		call(token, "PUT", "/api/v1/routes/" + route + "/stops/" + second,
				"{\"priority\":\"NORMAL\",\"locked\":true,\"version\":" + stopVersion + "}", null).andExpect(status().isOk());
		String third = JsonPath.read(r, "$.stops[2].id");
		long v3 = ((Number) JsonPath.read(r, "$.stops[2].version")).longValue();
		call(token, "PUT", "/api/v1/routes/" + route + "/stops/" + third,
				"{\"priority\":\"NORMAL\",\"locked\":false,\"windowStart\":\"06:00\",\"windowEnd\":\"07:00\",\"version\":" + v3 + "}",
				null).andExpect(status().isOk());

		String conflict = body(call(token, "POST", "/api/v1/routes/" + route + "/optimizations",
				"{\"departureTime\":\"08:00\"}", null).andExpect(status().isConflict())
			.andExpect(jsonPath("$.code").value("CONSTRAINT_DECISION_REQUIRED")));
		long revision = ((Number) JsonPath.read(conflict, "$.routeRevision")).longValue();
		assertThat(JsonPath.<String>read(conflict, "$.conflicts[0].constraint")).isEqualTo("WINDOW_ALREADY_CLOSED");

		// aprovação de OUTRA restrição não serve; de revisão antiga também não
		call(token, "POST", "/api/v1/routes/" + route + "/optimizations", """
				{"departureTime":"08:00","approvals":[{"stopId":"%s","constraint":"LOCK_OUT_OF_RANGE","routeRevision":%d}]}"""
			.formatted(third, revision), null).andExpect(status().isConflict())
			.andExpect(jsonPath("$.code").value("CONSTRAINT_DECISION_REQUIRED"));
		call(token, "POST", "/api/v1/routes/" + route + "/optimizations", """
				{"departureTime":"08:00","approvals":[{"stopId":"%s","constraint":"WINDOW_ALREADY_CLOSED","routeRevision":%d}]}"""
			.formatted(third, revision - 1), null).andExpect(status().isConflict())
			.andExpect(jsonPath("$.code").value("RELAXATION_OUTDATED"));

		String id = optimize(token, route, """
				{"departureTime":"08:00","approvals":[{"stopId":"%s","constraint":"WINDOW_ALREADY_CLOSED","routeRevision":%d}]}"""
			.formatted(third, revision));
		worker.processNext();
		String done = run(token, route, id);
		assertThat(JsonPath.<String>read(done, "$.status")).isEqualTo("SUCCEEDED");
		assertThat(JsonPath.<String>read(done, "$.proposal.sequence[1]")).isEqualTo(second); // travada na 2ª
		assertThat(JsonPath.<List<String>>read(done, "$.proposal.explanation.notes")).contains("USER_APPROVED_RELAXATIONS_APPLIED");
	}

	@Test
	void reoptimizationKeepsRealHistoryAndExcludesCompletedStops() throws Exception {
		String route = routeWithStops(token, 6, "RETURN_TO_START");
		String r = body(call(token, "GET", "/api/v1/routes/" + route, null, null));
		String third = JsonPath.read(r, "$.stops[2].id");
		String parcel = JsonPath.read(r, "$.stops[2].parcels[0].id");
		for (String to : new String[] { "EN_ROUTE", "AT_STOP", "DELIVERED" }) {
			call(token, "POST", "/api/v1/parcels/" + parcel + "/transitions", "{\"to\":\"" + to + "\"}", null).andExpect(status().isOk());
		}
		call(token, "POST", "/api/v1/routes/" + route + "/optimizations", "{}", null)
			.andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("ROUTE_IN_PROGRESS"));
		call(token, "POST", "/api/v1/routes/" + route + "/optimizations", "{\"kind\":\"REOPTIMIZE\"}", null)
			.andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("CURRENT_POSITION_REQUIRED"));

		String id = optimize(token, route, "{\"kind\":\"REOPTIMIZE\",\"currentPosition\":{\"lat\":-22.895,\"lng\":-47.06}}");
		worker.processNext();
		String done = run(token, route, id);
		assertThat(JsonPath.<String>read(done, "$.status")).isEqualTo("SUCCEEDED");
		assertThat(JsonPath.<List<String>>read(done, "$.proposal.completedInOrder")).containsExactly(third);
		assertThat(JsonPath.<List<String>>read(done, "$.proposal.futureSequence")).hasSize(5).doesNotContain(third);
		assertThat(JsonPath.<String>read(done, "$.proposal.sequence[0]")).isEqualTo(third);
		String applied = body(call(token, "POST", "/api/v1/routes/" + route + "/optimizations/" + id + "/apply", null, null)
			.andExpect(status().isOk()));
		assertThat(JsonPath.<String>read(applied, "$.currentVersion.kind")).isEqualTo("REOPTIMIZED");
		assertThat(new HashSet<>(JsonPath.<List<String>>read(applied, "$.stops[*].id"))).hasSize(6);
		assertThat(JsonPath.<Integer>read(applied, "$.progress.parcels")).isEqualTo(6);
	}

	@Test
	void infeasibleResultCanNeverBeApplied() throws Exception {
		String route = routeWithStops(token, 3, "OPEN");
		String id = optimize(token, route, "{}");
		worker.processNext();
		jdbc.update("UPDATE optimization_run SET result = jsonb_set(result, '{quality}', '\"INFEASIBLE\"') WHERE id = CAST(? AS uuid)", id);
		call(token, "POST", "/api/v1/routes/" + route + "/optimizations/" + id + "/apply", null, null)
			.andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("RESULT_INFEASIBLE"));
	}

	@Test
	void otherUsersCannotSeeCancelOrApply() throws Exception {
		String route = routeWithStops(token, 3, "OPEN");
		String id = optimize(token, route, "{}");
		worker.processNext();
		String intruder = TestUsers.newUserToken(mvc);
		String base = "/api/v1/routes/" + route + "/optimizations";
		call(intruder, "POST", base, "{}", null).andExpect(status().isNotFound());
		call(intruder, "GET", base + "/" + id, null, null).andExpect(status().isNotFound());
		call(intruder, "DELETE", base + "/" + id, null, null).andExpect(status().isNotFound());
		call(intruder, "POST", base + "/" + id + "/apply", null, null).andExpect(status().isNotFound());
		assertThat(JsonPath.<Object>read(run(token, route, id), "$.appliedAt")).isNull();
	}

	@Test
	void routeWithoutStopsIsRejectedUpFront() throws Exception {
		String route = JsonPath.read(body(call(token, "POST", "/api/v1/routes",
				"{\"serviceDate\":\"2026-12-20\",\"start\":{\"lat\":-22.9,\"lng\":-47.06}}", null)), "$.id");
		call(token, "POST", "/api/v1/routes/" + route + "/optimizations", "{}", null)
			.andExpect(status().isConflict()).andExpect(jsonPath("$.code").value("NO_STOPS"));
	}

}
