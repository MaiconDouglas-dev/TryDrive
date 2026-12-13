package br.dev.deliveryintelligence.subscriptions.api;

import static br.dev.deliveryintelligence.TestUsers.bearer;
import static org.assertj.core.api.Assertions.assertThat;
import static org.hamcrest.Matchers.contains;
import static org.hamcrest.Matchers.hasSize;
import static org.hamcrest.Matchers.nullValue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.sql.Timestamp;
import java.time.Instant;
import java.time.temporal.ChronoUnit;
import java.util.Map;
import java.util.UUID;
import java.util.stream.Collectors;
import java.util.stream.IntStream;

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

import tools.jackson.databind.json.JsonMapper;

import br.dev.deliveryintelligence.TestUsers;
import br.dev.deliveryintelligence.TestcontainersConfiguration;
import br.dev.deliveryintelligence.subscriptions.Entitlement;
import br.dev.deliveryintelligence.subscriptions.infra.PlanRepository;

/** Limites vêm do banco: o teste lê os valores semeados em vez de repeti-los no código. */
@SpringBootTest(properties = "di.identity.rate-limit.requests-per-ip=100000")
@AutoConfigureMockMvc
@Import(TestcontainersConfiguration.class)
class EntitlementsIT {

	final JsonMapper json = JsonMapper.builder().build();

	@Autowired
	MockMvc mvc;

	@Autowired
	JdbcTemplate jdbc;

	@Autowired
	PlanRepository plans;

	String token;

	@BeforeEach
	void setUp() throws Exception {
		token = TestUsers.newUserToken(mvc);
	}

	/** Integridade dos dados semeados: todo plano ativo define todas as chaves do catálogo, com o tipo certo. */
	@Test
	void everyActivePlanDefinesTheWholeCatalog() {
		assertThat(plans.findAllByActiveTrueOrderBySortOrder()).isNotEmpty()
			.allSatisfy(plan -> assertThat(plan.missingOrMistyped()).as(plan.getCode()).isEmpty());
	}

	@Test
	void requiresAuthentication() throws Exception {
		mvc.perform(get("/api/v1/me/entitlements")).andExpect(status().isUnauthorized());
		mvc.perform(get("/api/v1/plans")).andExpect(status().isUnauthorized());
	}

	@Test
	void userWithoutSubscriptionGetsTheDefaultPlan() throws Exception {
		mvc.perform(get("/api/v1/me/entitlements").header("Authorization", bearer(token)))
			.andExpect(status().isOk())
			.andExpect(jsonPath("$.plan.code").value("FREE"))
			.andExpect(jsonPath("$.source").value("DEFAULT"))
			.andExpect(jsonPath("$.validUntil").value(nullValue()))
			.andExpect(jsonPath("$.entitlements['route.max_stops']").value(seeded("FREE", Entitlement.ROUTE_MAX_STOPS)))
			.andExpect(jsonPath("$.entitlements['import.csv']").value(false));
	}

	@Test
	void plansCatalogIsOrderedAndCarriesPricesAsData() throws Exception {
		mvc.perform(get("/api/v1/plans").header("Authorization", bearer(token)))
			.andExpect(jsonPath("$[*].code", contains("FREE", "DAY_PASS", "PRO", "PREMIUM")))
			.andExpect(jsonPath("$[0].price").value(nullValue()))
			.andExpect(jsonPath("$[2].price.cents").value(
					jdbc.queryForObject("select price_cents from plan where code = 'PRO'", Integer.class)))
			.andExpect(jsonPath("$[2].price.period").value("MONTH"));
	}

	/** US-901 / UC-05: Free acima do limite recebe aviso claro; nada é gravado, nem a marcação do lote. */
	@Test
	void freePlanStopLimitBlocksCommitWithoutSideEffects() throws Exception {
		int limit = seeded("FREE", Entitlement.ROUTE_MAX_STOPS);
		String route = newRoute();
		String batch = newBatch(limit + 1);

		commit(route, batch)
			.andExpect(status().isForbidden())
			.andExpect(jsonPath("$.code").value("ENTITLEMENT_EXCEEDED"))
			.andExpect(jsonPath("$.entitlement").value("route.max_stops"))
			.andExpect(jsonPath("$.limit").value(limit));
		mvc.perform(get("/api/v1/routes/" + route).header("Authorization", bearer(token)))
			.andExpect(jsonPath("$.stops", hasSize(0)));
		mvc.perform(get("/api/v1/imports/" + batch).header("Authorization", bearer(token)))
			.andExpect(jsonPath("$.committedRouteId").value(nullValue()))
			.andExpect(jsonPath("$.readyToCommit").value(true));

		commit(route, newBatch(limit)).andExpect(status().isOk()).andExpect(jsonPath("$.stopsCreated").value(limit));
	}

	@Test
	void manualSubscriptionRaisesTheLimitWhileInEffect() throws Exception {
		int freeLimit = seeded("FREE", Entitlement.ROUTE_MAX_STOPS);
		UUID user = userIdOf(token);
		Instant now = Instant.now();
		subscribe(user, "PRO", now.minus(1, ChronoUnit.DAYS), now.plus(30, ChronoUnit.DAYS));

		mvc.perform(get("/api/v1/me/entitlements").header("Authorization", bearer(token)))
			.andExpect(jsonPath("$.plan.code").value("PRO"))
			.andExpect(jsonPath("$.source").value("SUBSCRIPTION"))
			.andExpect(jsonPath("$.validUntil").isNotEmpty())
			.andExpect(jsonPath("$.entitlements['route.max_stops']").value(seeded("PRO", Entitlement.ROUTE_MAX_STOPS)));
		commit(newRoute(), newBatch(freeLimit + 1)).andExpect(status().isOk());

		// Outro usuário continua no Free.
		String other = TestUsers.newUserToken(mvc);
		mvc.perform(get("/api/v1/me/entitlements").header("Authorization", bearer(other)))
			.andExpect(jsonPath("$.plan.code").value("FREE"));
	}

	@Test
	void expiredOrInactivePlanFallsBackToDefault() throws Exception {
		UUID user = userIdOf(token);
		Instant now = Instant.now();
		subscribe(user, "PREMIUM", now.minus(40, ChronoUnit.DAYS), now.minus(10, ChronoUnit.DAYS));
		mvc.perform(get("/api/v1/me/entitlements").header("Authorization", bearer(token)))
			.andExpect(jsonPath("$.plan.code").value("FREE"))
			.andExpect(jsonPath("$.source").value("DEFAULT"));

		String other = TestUsers.newUserToken(mvc);
		jdbc.update("insert into plan (code, name, active, sort_order) values ('RETIRED_" + Math.abs(user.hashCode())
				+ "', 'Antigo', false, 99)");
		subscribe(userIdOf(other), "RETIRED_" + Math.abs(user.hashCode()), now.minus(1, ChronoUnit.DAYS), null);
		mvc.perform(get("/api/v1/me/entitlements").header("Authorization", bearer(other)))
			.andExpect(jsonPath("$.plan.code").value("FREE"));
	}

	private int seeded(String plan, Entitlement entitlement) {
		return jdbc.queryForObject("select value_int from plan_entitlement where plan_code = ? and key = ?", Integer.class,
				plan, entitlement.key());
	}

	private void subscribe(UUID user, String plan, Instant startsAt, Instant endsAt) {
		jdbc.update("""
				insert into subscription (id, user_id, plan_code, status, starts_at, ends_at, source, created_at, version)
				values (?, ?, ?, 'ACTIVE', ?, ?, 'MANUAL', now(), 0)""", UUID.randomUUID(), user, plan,
				Timestamp.from(startsAt), endsAt == null ? null : Timestamp.from(endsAt));
	}

	private UUID userIdOf(String accessToken) {
		String payload = new String(java.util.Base64.getUrlDecoder().decode(accessToken.split("\\.")[1]));
		return UUID.fromString(JsonPath.read(payload, "$.sub"));
	}

	private String newRoute() throws Exception {
		return JsonPath.read(mvc.perform(post("/api/v1/routes").header("Authorization", bearer(token))
			.contentType(MediaType.APPLICATION_JSON).content("{\"serviceDate\":\"2026-12-14\"}"))
			.andReturn().getResponse().getContentAsString(), "$.id");
	}

	/** {@code count} endereços distintos (números diferentes na mesma rua). */
	private String newBatch(int count) throws Exception {
		String text = IntStream.rangeClosed(1, count)
			.mapToObj(i -> "Rua das Palmeiras, " + i + ", Centro, Campinas - SP, 13010-000")
			.collect(Collectors.joining("\n"));
		return JsonPath.read(mvc.perform(post("/api/v1/imports").header("Authorization", bearer(token))
			.contentType(MediaType.APPLICATION_JSON)
			.content(json.writeValueAsString(Map.of("source", "PASTE", "text", text))))
			.andExpect(status().isCreated()).andReturn().getResponse().getContentAsString(), "$.id");
	}

	private ResultActions commit(String route, String batch) throws Exception {
		return mvc.perform(post("/api/v1/routes/" + route + "/imports/" + batch + "/commit")
			.header("Authorization", bearer(token)));
	}

}
