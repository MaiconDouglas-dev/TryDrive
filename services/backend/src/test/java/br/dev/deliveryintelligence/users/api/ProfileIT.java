package br.dev.deliveryintelligence.users.api;

import static br.dev.deliveryintelligence.TestUsers.bearer;
import static org.hamcrest.Matchers.containsInAnyOrder;
import static org.hamcrest.Matchers.nullValue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;

import br.dev.deliveryintelligence.TestUsers;
import br.dev.deliveryintelligence.TestcontainersConfiguration;

@SpringBootTest(properties = "di.identity.rate-limit.requests-per-ip=100000")
@AutoConfigureMockMvc
@Import(TestcontainersConfiguration.class)
class ProfileIT {

	static final String BODY = """
			{"displayName":"Carlos","baseCity":"Campinas - SP","platforms":["SHOPEE","MERCADO_LIVRE"],
			 "navApp":"WAZE","locale":"pt-BR","theme":"DARK","defaultServiceTimeS":90%s}""";

	@Autowired
	MockMvc mvc;

	@Test
	void requiresAuthentication() throws Exception {
		mvc.perform(get("/api/v1/me")).andExpect(status().isUnauthorized());
	}

	@Test
	void returnsDefaultsBeforeFirstSaveThenPersists() throws Exception {
		String token = TestUsers.newUserToken(mvc);
		mvc.perform(get("/api/v1/me").header("Authorization", bearer(token)))
			.andExpect(status().isOk())
			.andExpect(jsonPath("$.navApp").value("GOOGLE_MAPS"))
			.andExpect(jsonPath("$.version").value(nullValue()));

		save(token, "").andExpect(status().isOk()).andExpect(jsonPath("$.version").value(0));

		mvc.perform(get("/api/v1/me").header("Authorization", bearer(token)))
			.andExpect(jsonPath("$.displayName").value("Carlos"))
			.andExpect(jsonPath("$.platforms", containsInAnyOrder("SHOPEE", "MERCADO_LIVRE")))
			.andExpect(jsonPath("$.theme").value("DARK"));
	}

	@Test
	void staleVersionIsRejectedWithConflict() throws Exception {
		String token = TestUsers.newUserToken(mvc);
		save(token, "").andExpect(status().isOk());
		save(token, ",\"version\":0").andExpect(status().isOk()).andExpect(jsonPath("$.version").value(1));
		save(token, ",\"version\":0")
			.andExpect(status().isConflict())
			.andExpect(jsonPath("$.code").value("VERSION_CONFLICT"));
	}

	@Test
	void invalidValuesAreRejected() throws Exception {
		String token = TestUsers.newUserToken(mvc);
		mvc.perform(put("/api/v1/me").header("Authorization", bearer(token)).contentType(MediaType.APPLICATION_JSON)
			.content(BODY.formatted("").replace("pt-BR", "xx")))
			.andExpect(status().isBadRequest())
			.andExpect(jsonPath("$.code").value("VALIDATION_FAILED"))
			.andExpect(jsonPath("$.field").value("locale"));
		mvc.perform(put("/api/v1/me").header("Authorization", bearer(token)).contentType(MediaType.APPLICATION_JSON)
			.content(BODY.formatted("").replace("SHOPEE", "IFOOD")))
			.andExpect(status().isBadRequest());
	}

	@Test
	void eachUserOnlySeesTheirOwnProfile() throws Exception {
		String alice = TestUsers.newUserToken(mvc);
		String bob = TestUsers.newUserToken(mvc);
		save(alice, "").andExpect(status().isOk());
		mvc.perform(get("/api/v1/me").header("Authorization", bearer(bob)))
			.andExpect(jsonPath("$.displayName").value(nullValue()));
	}

	private ResultActions save(String token, String extra) throws Exception {
		return mvc.perform(put("/api/v1/me").header("Authorization", bearer(token))
			.contentType(MediaType.APPLICATION_JSON)
			.content(BODY.formatted(extra)));
	}

}
