package br.dev.deliveryintelligence.platform.web;

import static br.dev.deliveryintelligence.TestUsers.bearer;
import static org.hamcrest.Matchers.not;
import static org.hamcrest.Matchers.containsString;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.patch;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;

import br.dev.deliveryintelligence.TestUsers;
import br.dev.deliveryintelligence.TestcontainersConfiguration;

/** Erros de framework também saem em RFC 9457 com {@code code} e sem ecoar o valor enviado. */
@SpringBootTest(properties = "di.identity.rate-limit.requests-per-ip=100000")
@AutoConfigureMockMvc
@Import(TestcontainersConfiguration.class)
class ErrorFormatIT {

	@Autowired
	MockMvc mvc;

	String token;

	@BeforeEach
	void setUp() throws Exception {
		token = TestUsers.newUserToken(mvc);
	}

	@Test
	void malformedJsonAndUnknownEnumDoNotEchoInput() throws Exception {
		mvc.perform(post("/api/v1/vehicles").header("Authorization", bearer(token)).contentType(MediaType.APPLICATION_JSON)
			.content("{\"type\":\"VALOR_SECRETO_XYZ\",\"name\":\"x\",\"fuelType\":\"FLEX\"}"))
			.andExpect(status().isBadRequest())
			.andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_PROBLEM_JSON))
			.andExpect(jsonPath("$.code").value("MALFORMED_REQUEST"))
			.andExpect(content().string(not(containsString("VALOR_SECRETO_XYZ"))));
		mvc.perform(post("/api/v1/vehicles").header("Authorization", bearer(token)).contentType(MediaType.APPLICATION_JSON)
			.content("{nao e json"))
			.andExpect(status().isBadRequest())
			.andExpect(jsonPath("$.code").value("MALFORMED_REQUEST"));
	}

	@Test
	void beanValidationListsFieldsWithoutValues() throws Exception {
		mvc.perform(post("/api/v1/auth/login").contentType(MediaType.APPLICATION_JSON)
			.content("{\"email\":\"\",\"password\":null}"))
			.andExpect(status().isBadRequest())
			.andExpect(jsonPath("$.code").value("VALIDATION_FAILED"))
			.andExpect(jsonPath("$.errors[*].field", org.hamcrest.Matchers.containsInAnyOrder("email", "password")));
	}

	@Test
	void badPathParameterNamesTheParameter() throws Exception {
		mvc.perform(get("/api/v1/routes/nao-e-uuid").header("Authorization", bearer(token)))
			.andExpect(status().isBadRequest())
			.andExpect(jsonPath("$.code").value("INVALID_PARAMETER"))
			.andExpect(jsonPath("$.field").value("id"))
			.andExpect(content().string(not(containsString("nao-e-uuid"))));
	}

	@Test
	void unknownPathWrongMethodAndMediaTypeHaveCodes() throws Exception {
		mvc.perform(get("/api/v1/nao-existe").header("Authorization", bearer(token)))
			.andExpect(status().isNotFound())
			.andExpect(jsonPath("$.code").value("NOT_FOUND"));
		mvc.perform(patch("/api/v1/vehicles").header("Authorization", bearer(token)))
			.andExpect(status().isMethodNotAllowed())
			.andExpect(jsonPath("$.code").value("METHOD_NOT_ALLOWED"));
		mvc.perform(post("/api/v1/vehicles").header("Authorization", bearer(token)).contentType(MediaType.TEXT_PLAIN).content("x"))
			.andExpect(status().isUnsupportedMediaType())
			.andExpect(jsonPath("$.code").value("UNSUPPORTED_MEDIA_TYPE"));
	}

	@Test
	void domainErrorsOfIdentityStillWin() throws Exception {
		mvc.perform(post("/api/v1/auth/login").contentType(MediaType.APPLICATION_JSON)
			.content("{\"email\":\"ninguem@example.com\",\"password\":\"senha-errada-1\"}"))
			.andExpect(status().isUnauthorized())
			.andExpect(jsonPath("$.code").value("INVALID_CREDENTIALS"));
	}

}
