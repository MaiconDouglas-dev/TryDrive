package br.dev.deliveryintelligence.security;

import static br.dev.deliveryintelligence.TestUsers.bearer;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.request;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.TreeSet;
import java.util.UUID;

import com.jayway.jsonpath.JsonPath;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.http.HttpMethod;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.web.method.HandlerMethod;
import org.springframework.web.servlet.mvc.method.annotation.RequestMappingHandlerMapping;

import br.dev.deliveryintelligence.TestCommits;
import br.dev.deliveryintelligence.TestUsers;
import br.dev.deliveryintelligence.TestcontainersConfiguration;
import br.dev.deliveryintelligence.platform.CurrentSession;
import br.dev.deliveryintelligence.platform.CurrentUser;

/**
 * US-1001: varredura de autenticação e de acesso cruzado (BOLA) em TODOS os endpoints da API. Um endpoint novo quebra
 * {@link #inventoryIsFullyClassified()} até ser classificado aqui — e, se recebe ids, coberto pela varredura de BOLA.
 */
@SpringBootTest(properties = "di.identity.rate-limit.requests-per-ip=100000")
@AutoConfigureMockMvc
@Import(TestcontainersConfiguration.class)
class ApiSecuritySweepIT {

	enum Access {

		/** Sem token (autenticação em si). */
		PUBLIC,
		/** Autenticado, sem id na URL: só enxerga o próprio usuário. */
		SELF,
		/** Autenticado, dado global não pessoal (catálogo). */
		CATALOG,
		/** Autenticado, recebe ids de recursos: coberto pela varredura de BOLA. */
		OWNED

	}

	static final Map<String, Access> INVENTORY = Map.ofEntries(
			Map.entry("POST /api/v1/auth/register", Access.PUBLIC),
			Map.entry("POST /api/v1/auth/login", Access.PUBLIC),
			Map.entry("POST /api/v1/auth/refresh", Access.PUBLIC),
			Map.entry("POST /api/v1/auth/logout", Access.PUBLIC),
			Map.entry("POST /api/v1/auth/logout-all", Access.SELF),
			Map.entry("POST /api/v1/auth/password/forgot", Access.PUBLIC),
			Map.entry("POST /api/v1/auth/password/reset", Access.PUBLIC),
			Map.entry("POST /api/v1/auth/federated/nonce", Access.PUBLIC),
			Map.entry("POST /api/v1/auth/federated/google", Access.PUBLIC),
			Map.entry("POST /api/v1/auth/federated/apple", Access.PUBLIC),
			Map.entry("GET /api/v1/me", Access.SELF),
			Map.entry("PUT /api/v1/me", Access.SELF),
			Map.entry("GET /api/v1/me/entitlements", Access.SELF),
			Map.entry("GET /api/v1/plans", Access.CATALOG),
			Map.entry("GET /api/v1/account", Access.SELF),
			Map.entry("POST /api/v1/account/reauthenticate", Access.SELF),
			Map.entry("POST /api/v1/account/reauthenticate/{provider}", Access.SELF),
			Map.entry("POST /api/v1/account/password", Access.SELF),
			Map.entry("GET /api/v1/account/sessions", Access.SELF),
			Map.entry("DELETE /api/v1/account/sessions/{sessionId}", Access.OWNED),
			Map.entry("POST /api/v1/account/sessions/revoke-others", Access.SELF),
			Map.entry("GET /api/v1/account/sign-in-methods", Access.SELF),
			Map.entry("POST /api/v1/account/sign-in-methods/{provider}", Access.SELF),
			Map.entry("POST /api/v1/account/sign-in-methods/{provider}/unlink", Access.SELF),
			Map.entry("POST /api/v1/account/export", Access.SELF),
			Map.entry("POST /api/v1/account/deletion", Access.SELF),
			Map.entry("GET /api/v1/vehicles", Access.SELF),
			Map.entry("POST /api/v1/vehicles", Access.SELF),
			Map.entry("GET /api/v1/vehicles/{id}", Access.OWNED),
			Map.entry("PUT /api/v1/vehicles/{id}", Access.OWNED),
			Map.entry("DELETE /api/v1/vehicles/{id}", Access.OWNED),
			Map.entry("POST /api/v1/imports", Access.SELF),
			Map.entry("GET /api/v1/imports/{id}", Access.OWNED),
			Map.entry("PUT /api/v1/imports/{id}/lines/{lineNo}", Access.OWNED),
			Map.entry("PUT /api/v1/imports/{id}/lines/{lineNo}/location", Access.OWNED),
			Map.entry("POST /api/v1/imports/{id}/geocoding/retry", Access.OWNED),
			Map.entry("POST /api/v1/imports/{id}/commit-recovery", Access.OWNED),
			Map.entry("GET /api/v1/address-memory", Access.SELF),
			Map.entry("DELETE /api/v1/address-memory/{id}", Access.OWNED),
			Map.entry("GET /api/v1/routes", Access.SELF),
			Map.entry("POST /api/v1/routes", Access.SELF),
			Map.entry("GET /api/v1/routes/{id}", Access.OWNED),
			Map.entry("PUT /api/v1/routes/{id}", Access.OWNED),
			Map.entry("DELETE /api/v1/routes/{id}", Access.OWNED),
			Map.entry("POST /api/v1/routes/{id}/imports/{batchId}/commit", Access.OWNED),
			Map.entry("PUT /api/v1/routes/{id}/sequence", Access.OWNED),
			Map.entry("PUT /api/v1/routes/{id}/stops/{stopId}", Access.OWNED),
			Map.entry("GET /api/v1/routes/{id}/versions", Access.OWNED),
			Map.entry("POST /api/v1/routes/{routeId}/optimizations", Access.OWNED),
			Map.entry("GET /api/v1/routes/{routeId}/optimizations/{optimizationId}", Access.OWNED),
			Map.entry("DELETE /api/v1/routes/{routeId}/optimizations/{optimizationId}", Access.OWNED),
			Map.entry("POST /api/v1/routes/{routeId}/optimizations/{optimizationId}/apply", Access.OWNED),
			Map.entry("POST /api/v1/parcels/{id}/transitions", Access.OWNED));

	@Autowired
	MockMvc mvc;

	@Autowired
	org.springframework.jdbc.core.JdbcTemplate jdbc;

	@Autowired
	@Qualifier("requestMappingHandlerMapping")
	RequestMappingHandlerMapping mappings;

	@Test
	void inventoryIsFullyClassified() {
		assertThat(discovered().keySet()).as("endpoints da API sem classificação de segurança neste teste")
			.containsExactlyInAnyOrderElementsOf(INVENTORY.keySet());
	}

	/**
	 * Todo endpoint de usuário recebe {@link CurrentUser} ou {@link CurrentSession}: o escopo vem do token, nunca de um
	 * id enviado.
	 */
	@Test
	void everyUserScopedEndpointResolvesTheCurrentUser() {
		discovered().forEach((endpoint, method) -> {
			Access access = INVENTORY.get(endpoint);
			if (access == Access.SELF || access == Access.OWNED) {
				List<Class<?>> types = Arrays.stream(method.getMethodParameters())
					.<Class<?>>map(p -> p.getParameterType()).toList();
				assertThat(types).as(endpoint).anyMatch(t -> CurrentUser.class.equals(t) || CurrentSession.class.equals(t));
			}
		});
	}

	@Test
	void everyNonPublicEndpointRequiresAuthentication() throws Exception {
		for (String endpoint : INVENTORY.keySet()) {
			if (INVENTORY.get(endpoint) == Access.PUBLIC) {
				continue;
			}
			String[] parts = endpoint.split(" ");
			String path = parts[1].replaceAll("\\{lineNo}", "1").replaceAll("\\{[^}]+}", UUID.randomUUID().toString());
			int status = mvc.perform(request(HttpMethod.valueOf(parts[0]), path).contentType(MediaType.APPLICATION_JSON).content("{}"))
				.andReturn().getResponse().getStatus();
			assertThat(status).as(endpoint).isEqualTo(401);
		}
	}

	/** Intruso autenticado tenta toda operação com ids do dono: sempre 404, igual a id inexistente, e nada muda. */
	@Test
	void noEndpointCrossesUsers() throws Exception {
		String owner = TestUsers.newUserToken(mvc);
		String vehicle = id(call(owner, "POST", "/api/v1/vehicles", "{\"type\":\"CAR\",\"name\":\"Carro\",\"fuelType\":\"FLEX\"}"));
		String route = id(call(owner, "POST", "/api/v1/routes", "{\"serviceDate\":\"2026-12-20\",\"vehicleId\":\"" + vehicle + "\"}"));
		String committed = id(call(owner, "POST", "/api/v1/imports",
				"{\"source\":\"PASTE\",\"text\":\"#BR111111111BR Rua A, 10, Centro, Campinas - SP, 13010-000\"}"));
		String body = TestCommits.commit(mvc, owner, route, committed)
			.andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
		String stop = JsonPath.read(body, "$.route.stops[0].id");
		String parcel = JsonPath.read(body, "$.route.stops[0].parcels[0].id");
		String openBatch = id(call(owner, "POST", "/api/v1/imports",
				"{\"source\":\"PASTE\",\"text\":\"Rua B, 20, Centro, Campinas - SP, 13010-100\"}"));

		// memória privada do dono (inserida direto: a base geográfica não é carregada neste teste)
		String ownerId = JsonPath.read(new String(java.util.Base64.getUrlDecoder().decode(owner.split("\\.")[1]),
				java.nio.charset.StandardCharsets.UTF_8), "$.sub");
		String memory = UUID.randomUUID().toString();
		jdbc.update("""
				INSERT INTO address_memory (id, user_id, address_key, lat, lng, source, created_at, updated_at)
				VALUES (CAST(? AS uuid), CAST(? AS uuid), 'RUA B|20|13010100', -22.9, -47.06, 'MANUAL', now(), now())""",
				memory, ownerId);

		// execução de otimização do dono (inserida direto: o worker não roda neste teste)
		String run = UUID.randomUUID().toString();
		jdbc.update("""
				INSERT INTO optimization_run (id, route_id, user_id, kind, objective, status, route_revision, request,
				                              request_hash, max_attempts, queued_at, expires_at)
				VALUES (CAST(? AS uuid), CAST(? AS uuid), CAST(? AS uuid), 'OPTIMIZE', 'DURATION', 'QUEUED', 0, '{}',
				        'x', 3, now(), now() + interval '1 hour')""", run, route, ownerId);

		Map<String, String> before = snapshot(owner, route, vehicle, openBatch);

		String intruder = TestUsers.newUserToken(mvc);
		String intruderRoute = id(call(intruder, "POST", "/api/v1/routes", "{\"serviceDate\":\"2026-12-20\"}"));
		record Attempt(String endpoint, String method, String path, String body) {
		}
		List<Attempt> attempts = List.of(
				new Attempt("GET /api/v1/vehicles/{id}", "GET", "/api/v1/vehicles/" + vehicle, null),
				new Attempt("PUT /api/v1/vehicles/{id}", "PUT", "/api/v1/vehicles/" + vehicle,
						"{\"type\":\"VAN\",\"name\":\"Roubado\",\"fuelType\":\"FLEX\"}"),
				new Attempt("DELETE /api/v1/vehicles/{id}", "DELETE", "/api/v1/vehicles/" + vehicle, null),
				new Attempt("GET /api/v1/imports/{id}", "GET", "/api/v1/imports/" + openBatch, null),
				new Attempt("PUT /api/v1/imports/{id}/lines/{lineNo}", "PUT", "/api/v1/imports/" + openBatch + "/lines/1",
						"{\"resolution\":\"IGNORED\"}"),
				new Attempt("PUT /api/v1/imports/{id}/lines/{lineNo}/location", "PUT",
						"/api/v1/imports/" + openBatch + "/lines/1/location", "{\"lat\":-22.9,\"lng\":-47.06}"),
				new Attempt("PUT /api/v1/imports/{id}/lines/{lineNo}/location", "PUT",
						"/api/v1/imports/" + openBatch + "/lines/1/location", "{\"candidateRank\":0}"),
				new Attempt("POST /api/v1/imports/{id}/geocoding/retry", "POST",
						"/api/v1/imports/" + openBatch + "/geocoding/retry", null),
				// Lote aberto (não pode ser encerrado por outra conta) e lote usado (não pode revelar a rota).
				new Attempt("POST /api/v1/imports/{id}/commit-recovery", "POST",
						"/api/v1/imports/" + openBatch + "/commit-recovery",
						"{\"version\":0,\"onDuplicateParcel\":\"REJECT\",\"routeId\":\"" + route + "\"}"),
				new Attempt("POST /api/v1/imports/{id}/commit-recovery", "POST",
						"/api/v1/imports/" + committed + "/commit-recovery",
						"{\"version\":0,\"onDuplicateParcel\":\"REJECT\",\"routeId\":\"" + intruderRoute + "\"}"),
				new Attempt("DELETE /api/v1/address-memory/{id}", "DELETE", "/api/v1/address-memory/" + memory, null),
				new Attempt("GET /api/v1/routes/{id}", "GET", "/api/v1/routes/" + route, null),
				new Attempt("PUT /api/v1/routes/{id}", "PUT", "/api/v1/routes/" + route, "{\"serviceDate\":\"2026-12-31\"}"),
				new Attempt("DELETE /api/v1/routes/{id}", "DELETE", "/api/v1/routes/" + route, null),
				new Attempt("POST /api/v1/routes/{id}/imports/{batchId}/commit", "POST",
						"/api/v1/routes/" + route + "/imports/" + openBatch + "/commit?version=0", null),
				new Attempt("POST /api/v1/routes/{id}/imports/{batchId}/commit", "POST",
						"/api/v1/routes/" + intruderRoute + "/imports/" + openBatch + "/commit?version=0", null),
				new Attempt("PUT /api/v1/routes/{id}/sequence", "PUT", "/api/v1/routes/" + route + "/sequence",
						"{\"stopIds\":[\"" + stop + "\"]}"),
				new Attempt("PUT /api/v1/routes/{id}/stops/{stopId}", "PUT", "/api/v1/routes/" + route + "/stops/" + stop,
						"{\"locked\":true,\"priority\":\"URGENT\"}"),
				new Attempt("GET /api/v1/routes/{id}/versions", "GET", "/api/v1/routes/" + route + "/versions", null),
				new Attempt("POST /api/v1/routes/{routeId}/optimizations", "POST",
						"/api/v1/routes/" + route + "/optimizations", "{}"),
				new Attempt("GET /api/v1/routes/{routeId}/optimizations/{optimizationId}", "GET",
						"/api/v1/routes/" + route + "/optimizations/" + run, null),
				new Attempt("GET /api/v1/routes/{routeId}/optimizations/{optimizationId}", "GET",
						"/api/v1/routes/" + intruderRoute + "/optimizations/" + run, null),
				new Attempt("DELETE /api/v1/routes/{routeId}/optimizations/{optimizationId}", "DELETE",
						"/api/v1/routes/" + route + "/optimizations/" + run, null),
				new Attempt("DELETE /api/v1/routes/{routeId}/optimizations/{optimizationId}", "DELETE",
						"/api/v1/routes/" + intruderRoute + "/optimizations/" + run, null),
				new Attempt("POST /api/v1/routes/{routeId}/optimizations/{optimizationId}/apply", "POST",
						"/api/v1/routes/" + route + "/optimizations/" + run + "/apply", null),
				new Attempt("POST /api/v1/routes/{routeId}/optimizations/{optimizationId}/apply", "POST",
						"/api/v1/routes/" + intruderRoute + "/optimizations/" + run + "/apply", null),
				new Attempt("POST /api/v1/parcels/{id}/transitions", "POST", "/api/v1/parcels/" + parcel + "/transitions",
						"{\"to\":\"EN_ROUTE\"}"),
				new Attempt("DELETE /api/v1/account/sessions/{sessionId}", "DELETE",
						"/api/v1/account/sessions/" + JsonPath.read(new String(java.util.Base64.getUrlDecoder()
							.decode(owner.split("\\.")[1]), java.nio.charset.StandardCharsets.UTF_8), "$.sid"), null));

		Set<String> covered = new TreeSet<>();
		List<String> failures = new ArrayList<>();
		for (Attempt a : attempts) {
			var response = call(intruder, a.method(), a.path(), a.body()).andReturn().getResponse();
			covered.add(a.endpoint());
			if (response.getStatus() != 404 || !"NOT_FOUND".equals(JsonPath.read(response.getContentAsString(), "$.code"))) {
				failures.add(a.endpoint() + " → " + response.getStatus());
			}
		}
		assertThat(failures).as("operações que atravessaram usuários").isEmpty();
		assertThat(covered).as("endpoints OWNED sem tentativa de BOLA")
			.containsAll(INVENTORY.entrySet().stream().filter(e -> e.getValue() == Access.OWNED).map(Map.Entry::getKey).toList());

		// Referência alheia no corpo de endpoint SELF: veículo do dono numa rota do intruso.
		call(intruder, "POST", "/api/v1/routes", "{\"serviceDate\":\"2026-12-20\",\"vehicleId\":\"" + vehicle + "\"}")
			.andExpect(status().isBadRequest()).andExpect(jsonPath("$.field").value("vehicleId"));
		call(intruder, "PUT", "/api/v1/routes/" + intruderRoute,
				"{\"serviceDate\":\"2026-12-20\",\"vehicleId\":\"" + vehicle + "\"}")
			.andExpect(status().isBadRequest()).andExpect(jsonPath("$.field").value("vehicleId"));

		assertThat(snapshot(owner, route, vehicle, openBatch)).as("dados do dono depois da varredura").isEqualTo(before);
	}

	private Map<String, String> snapshot(String token, String route, String vehicle, String batch) throws Exception {
		return Map.of("route", get(token, "/api/v1/routes/" + route), "vehicle", get(token, "/api/v1/vehicles/" + vehicle),
				"batch", get(token, "/api/v1/imports/" + batch), "versions", get(token, "/api/v1/routes/" + route + "/versions"),
				"memory", get(token, "/api/v1/address-memory"),
				"runs", String.valueOf(jdbc.queryForList("SELECT id, status, applied_at FROM optimization_run WHERE route_id = CAST(? AS uuid) ORDER BY id", route)));
	}

	private String get(String token, String path) throws Exception {
		return call(token, "GET", path, null).andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
	}

	private ResultActions call(String token, String method, String path, String body) throws Exception {
		var builder = request(HttpMethod.valueOf(method), path).header("Authorization", bearer(token))
			.header("Idempotency-Key", TestCommits.newKey());
		if (body != null) {
			builder.contentType(MediaType.APPLICATION_JSON).content(body);
		}
		return mvc.perform(builder);
	}

	private static String id(ResultActions result) throws Exception {
		return JsonPath.read(result.andReturn().getResponse().getContentAsString(), "$.id");
	}

	private Map<String, HandlerMethod> discovered() {
		Map<String, HandlerMethod> endpoints = new java.util.HashMap<>();
		mappings.getHandlerMethods().forEach((info, method) -> {
			if (info.getPathPatternsCondition() == null) {
				return;
			}
			for (String path : info.getPathPatternsCondition().getPatternValues()) {
				if (path.startsWith("/api/")) {
					info.getMethodsCondition().getMethods().forEach(m -> endpoints.put(m.name() + " " + path, method));
				}
			}
		});
		return endpoints;
	}

}
