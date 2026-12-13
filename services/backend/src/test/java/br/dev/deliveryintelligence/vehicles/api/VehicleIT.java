package br.dev.deliveryintelligence.vehicles.api;

import static br.dev.deliveryintelligence.TestUsers.bearer;
import static org.assertj.core.api.Assertions.assertThat;
import static org.hamcrest.Matchers.hasSize;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.util.UUID;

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

import br.dev.deliveryintelligence.TestUsers;
import br.dev.deliveryintelligence.TestcontainersConfiguration;

@SpringBootTest(properties = { "di.identity.rate-limit.requests-per-ip=100000", "di.vehicles.max-per-user=3" })
@AutoConfigureMockMvc
@Import(TestcontainersConfiguration.class)
class VehicleIT {

	static final String MOTO = """
			{"type":"MOTORCYCLE","name":"CG 160","fuelType":"FLEX","consumptionKmPerUnit":38,"fuelPriceCents":629%s}""";

	static final String VAN = """
			{"type":"VAN","name":"Fiorino","fuelType":"FLEX","consumptionKmPerUnit":10.5,"fuelPriceCents":599,
			 "costPerKmOverrideCents":95.5,"capacityVolumeL":3200,"capacityWeightKg":650%s}""";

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
		mvc.perform(get("/api/v1/vehicles")).andExpect(status().isUnauthorized());
	}

	@Test
	void createReturnsCalculatedCostAndWarnings() throws Exception {
		create(token, MOTO.formatted(""))
			.andExpect(status().isCreated())
			.andExpect(header().string("Location", org.hamcrest.Matchers.startsWith("/api/v1/vehicles/")))
			.andExpect(jsonPath("$.costPerKm.cents").value(16.55))
			.andExpect(jsonPath("$.costPerKm.source").value("FUEL_ONLY"))
			.andExpect(jsonPath("$.energyUnit").value("LITER"))
			.andExpect(jsonPath("$.routingProfile").value("car"))
			.andExpect(jsonPath("$.warnings[0]").value("MOTORCYCLE_ROUTED_AS_CAR"))
			.andExpect(jsonPath("$.version").value(0));
	}

	@Test
	void overrideCostIsUsedAndListIsOrderedByCreation() throws Exception {
		create(token, MOTO.formatted("")).andExpect(status().isCreated());
		create(token, VAN.formatted(""))
			.andExpect(jsonPath("$.costPerKm.cents").value(95.5))
			.andExpect(jsonPath("$.costPerKm.source").value("OVERRIDE"));

		mvc.perform(get("/api/v1/vehicles").header("Authorization", bearer(token)))
			.andExpect(status().isOk())
			.andExpect(jsonPath("$", hasSize(2)))
			.andExpect(jsonPath("$[0].name").value("CG 160"))
			.andExpect(jsonPath("$[1].name").value("Fiorino"));
	}

	@Test
	void replaceUpdatesAndChecksVersion() throws Exception {
		String id = idOf(create(token, MOTO.formatted("")));
		replace(token, id, VAN.formatted(",\"version\":0"))
			.andExpect(status().isOk())
			.andExpect(jsonPath("$.name").value("Fiorino"))
			.andExpect(jsonPath("$.version").value(1));
		replace(token, id, MOTO.formatted(",\"version\":0"))
			.andExpect(status().isConflict())
			.andExpect(jsonPath("$.code").value("VERSION_CONFLICT"));
	}

	@Test
	void invalidValuesAreRejectedWithField() throws Exception {
		create(token, MOTO.formatted("").replace("629", "0"))
			.andExpect(status().isBadRequest())
			.andExpect(jsonPath("$.code").value("VALIDATION_FAILED"))
			.andExpect(jsonPath("$.field").value("fuelPriceCents"));
		create(token, MOTO.formatted("").replace("MOTORCYCLE", "BICYCLE")).andExpect(status().isBadRequest());
		create(token, "{\"type\":\"CAR\",\"fuelType\":\"FLEX\"}")
			.andExpect(status().isBadRequest())
			.andExpect(jsonPath("$.field").value("name"));
	}

	@Test
	void deleteArchivesAndHidesTheVehicle() throws Exception {
		String id = idOf(create(token, MOTO.formatted("")));
		mvc.perform(delete("/api/v1/vehicles/" + id).header("Authorization", bearer(token)))
			.andExpect(status().isNoContent());

		mvc.perform(get("/api/v1/vehicles/" + id).header("Authorization", bearer(token))).andExpect(status().isNotFound());
		mvc.perform(get("/api/v1/vehicles").header("Authorization", bearer(token))).andExpect(jsonPath("$", hasSize(0)));
		Integer kept = jdbc.queryForObject("select count(*) from vehicle where id = ?::uuid and archived_at is not null",
				Integer.class, id);
		assertThat(kept).isEqualTo(1);
	}

	@Test
	void limitOfActiveVehiclesPerUser() throws Exception {
		for (int i = 0; i < 3; i++) {
			create(token, MOTO.formatted("")).andExpect(status().isCreated());
		}
		create(token, MOTO.formatted(""))
			.andExpect(status().isConflict())
			.andExpect(jsonPath("$.code").value("VEHICLE_LIMIT_REACHED"));
	}

	/** BOLA: outro usuário não lê, não altera, não arquiva e nem descobre que o veículo existe. */
	@Test
	void anotherUserCannotSeeOrTouchTheVehicle() throws Exception {
		String id = idOf(create(token, MOTO.formatted("")));
		String intruder = TestUsers.newUserToken(mvc);

		mvc.perform(get("/api/v1/vehicles/" + id).header("Authorization", bearer(intruder)))
			.andExpect(status().isNotFound())
			.andExpect(jsonPath("$.code").value("NOT_FOUND"));
		replace(intruder, id, VAN.formatted("")).andExpect(status().isNotFound());
		mvc.perform(delete("/api/v1/vehicles/" + id).header("Authorization", bearer(intruder)))
			.andExpect(status().isNotFound());
		mvc.perform(get("/api/v1/vehicles").header("Authorization", bearer(intruder)))
			.andExpect(jsonPath("$", hasSize(0)));

		// Mesma resposta de um id que não existe: não dá para sondar ids alheios.
		mvc.perform(get("/api/v1/vehicles/" + UUID.randomUUID()).header("Authorization", bearer(intruder)))
			.andExpect(status().isNotFound())
			.andExpect(jsonPath("$.code").value("NOT_FOUND"));

		mvc.perform(get("/api/v1/vehicles/" + id).header("Authorization", bearer(token)))
			.andExpect(status().isOk())
			.andExpect(jsonPath("$.name").value("CG 160"));
	}

	@Test
	void malformedIdIsBadRequest() throws Exception {
		mvc.perform(get("/api/v1/vehicles/nao-e-uuid").header("Authorization", bearer(token)))
			.andExpect(status().isBadRequest());
	}

	private ResultActions create(String accessToken, String body) throws Exception {
		return mvc.perform(post("/api/v1/vehicles").header("Authorization", bearer(accessToken))
			.contentType(MediaType.APPLICATION_JSON).content(body));
	}

	private ResultActions replace(String accessToken, String id, String body) throws Exception {
		return mvc.perform(put("/api/v1/vehicles/" + id).header("Authorization", bearer(accessToken))
			.contentType(MediaType.APPLICATION_JSON).content(body));
	}

	private static String idOf(ResultActions result) throws Exception {
		return JsonPath.read(result.andReturn().getResponse().getContentAsString(), "$.id");
	}

}
