package br.dev.deliveryintelligence.addresses.api;

import static br.dev.deliveryintelligence.TestUsers.bearer;
import static org.hamcrest.Matchers.contains;
import static org.hamcrest.Matchers.hasItem;
import static org.hamcrest.Matchers.hasSize;
import static org.hamcrest.Matchers.not;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.util.Map;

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

@SpringBootTest(properties = "di.identity.rate-limit.requests-per-ip=100000")
@AutoConfigureMockMvc
@Import(TestcontainersConfiguration.class)
class ImportIT {

	static final String ROUTE = """
			#BR111111111BR Rua das Palmeiras, 100 - Apto 11 - Centro, Campinas - SP, 13010-000

			#BR222222222BR R. das Palmeiras, 100 - Apto 52 - Centro, Campinas - SP, 13010-000
			#BR333333333BR Rua das Palmeiras, nº 100, Apto 103, Centro, Campinas/SP, CEP 13010-000
			Rua São Bento, S/N, Centro, Campinas - SP, 13010-200
			Av. Brasil, Jardim América, Campinas - SP, 13010-300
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
		mvc.perform(get("/api/v1/imports/" + java.util.UUID.randomUUID())).andExpect(status().isUnauthorized());
	}

	@Test
	void pastedListIsParsedCheckedAndGroupedIntoStops() throws Exception {
		importText(token, ROUTE)
			.andExpect(status().isCreated())
			.andExpect(jsonPath("$.stats.lines").value(5))
			.andExpect(jsonPath("$.stats.needsReview").value(1))
			.andExpect(jsonPath("$.stats.warnings").value(1))
			.andExpect(jsonPath("$.stats.stops").value(3))
			.andExpect(jsonPath("$.readyToCommit").value(false))
			// 3 encomendas no mesmo prédio = 1 parada com 3 encomendas
			.andExpect(jsonPath("$.stopGroups[0].lineNos", contains(1, 2, 3)))
			.andExpect(jsonPath("$.stopGroups[0].parcels").value(3))
			.andExpect(jsonPath("$.lines[0].fields.street").value("Rua das Palmeiras"))
			.andExpect(jsonPath("$.lines[0].fields.complement").value("Apto 11"))
			.andExpect(jsonPath("$.lines[0].fields.parcelId").value("BR111111111BR"))
			.andExpect(jsonPath("$.lines[0].status").value("OK"))
			.andExpect(jsonPath("$.lines[3].issues[0].code").value("NO_NUMBER"))
			.andExpect(jsonPath("$.lines[3].status").value("WARNING"))
			.andExpect(jsonPath("$.lines[4].issues[0].code").value("MISSING_NUMBER"))
			.andExpect(jsonPath("$.lines[4].status").value("NEEDS_REVIEW"));
	}

	@Test
	void fixingALineRecalculatesIssuesAndUnblocksTheBatch() throws Exception {
		String id = idOf(importText(token, ROUTE));
		resolve(token, id, 5, Map.of("resolution", "FIXED", "version", 0, "fields",
				Map.of("street", "Av. Brasil", "number", "500", "district", "Jardim América", "city", "Campinas",
						"state", "SP", "postalCode", "13010-300")))
			.andExpect(status().isOk())
			.andExpect(jsonPath("$.lines[4].status").value("OK"))
			.andExpect(jsonPath("$.lines[4].resolution").value("FIXED"))
			.andExpect(jsonPath("$.lines[4].fields.postalCode").value("13010300"))
			.andExpect(jsonPath("$.readyToCommit").value(true))
			.andExpect(jsonPath("$.stats.stops").value(3))
			.andExpect(jsonPath("$.version").value(1));
	}

	/** CTO REVIEW 011-R1, item 5: corrigir pelo texto, no mesmo lote, com o mesmo leitor da colagem. */
	@Test
	void fixingALineByTextKeepsTheBatchAndRereadsTheLine() throws Exception {
		String id = idOf(importText(token, ROUTE));
		resolve(token, id, 5, Map.of("resolution", "FIXED", "version", 0, "text",
				"Av. Brasil, 500, Jardim América, Campinas - SP, 13010-300"))
			.andExpect(status().isOk())
			.andExpect(jsonPath("$.id").value(id))
			.andExpect(jsonPath("$.lines[4].fields.number").value("500"))
			.andExpect(jsonPath("$.lines[4].resolution").value("FIXED"))
			.andExpect(jsonPath("$.lines[4].status").value("OK"))
			.andExpect(jsonPath("$.lines[4].raw").value("Av. Brasil, Jardim América, Campinas - SP, 13010-300"))
			.andExpect(jsonPath("$.lines[4].geo.status").value("PENDING"))
			.andExpect(jsonPath("$.lines[0].resolution").value("PENDING"))
			.andExpect(jsonPath("$.version").value(1));
		// Um texto que continua incompleto não libera a linha: os problemas são recalculados.
		resolve(token, id, 4, Map.of("resolution", "FIXED", "text", "Rua São Bento, Centro, Campinas - SP, 13010-200"))
			.andExpect(jsonPath("$.lines[3].issues[0].code").value("MISSING_NUMBER"))
			.andExpect(jsonPath("$.lines[3].status").value("NEEDS_REVIEW"));
		resolve(token, id, 4, Map.of("resolution", "ACCEPTED", "text", "Rua São Bento, 20"))
			.andExpect(status().isBadRequest()).andExpect(jsonPath("$.field").value("text"));
		resolve(token, id, 4, Map.of("resolution", "FIXED", "text", "Rua A, 1",
				"fields", Map.of("street", "Rua A", "number", "1")))
			.andExpect(status().isBadRequest()).andExpect(jsonPath("$.field").value("text"));
		resolve(token, id, 4, Map.of("resolution", "FIXED", "text", "  "))
			.andExpect(status().isBadRequest()).andExpect(jsonPath("$.field").value("text"));
		resolve(token, id, 4, Map.of("resolution", "FIXED", "text", "x".repeat(301)))
			.andExpect(status().isBadRequest()).andExpect(jsonPath("$.field").value("text"));
		Integer batches = jdbc.queryForObject("select count(*) from import_batch where id = ?::uuid", Integer.class, id);
		org.assertj.core.api.Assertions.assertThat(batches).isEqualTo(1);
	}

	@Test
	void acceptingAnErrorKeepsTheIssueButUnblocks() throws Exception {
		String id = idOf(importText(token, ROUTE));
		resolve(token, id, 5, Map.of("resolution", "ACCEPTED"))
			.andExpect(jsonPath("$.lines[4].issues[0].code").value("MISSING_NUMBER"))
			.andExpect(jsonPath("$.lines[4].status").value("WARNING"))
			.andExpect(jsonPath("$.readyToCommit").value(true));
	}

	@Test
	void ignoringADuplicateClearsItFromTheOtherLineButKeepsTheRow() throws Exception {
		String line = "#BR999999999BR Rua A, 10, Centro, Campinas - SP, 13010-000";
		String id = idOf(importText(token, line + "\n" + line).andExpect(jsonPath("$.lines[1].issues[0].code").value("DUPLICATE_PARCEL")));

		resolve(token, id, 2, Map.of("resolution", "IGNORED"))
			.andExpect(jsonPath("$.lines", hasSize(2)))
			.andExpect(jsonPath("$.lines[1].status").value("IGNORED"))
			.andExpect(jsonPath("$.lines[0].issues", hasSize(0)))
			.andExpect(jsonPath("$.stats.ignored").value(1))
			.andExpect(jsonPath("$.stats.stops").value(1));
		Integer rows = jdbc.queryForObject("select count(*) from import_line where batch_id = ?::uuid", Integer.class, id);
		org.assertj.core.api.Assertions.assertThat(rows).isEqualTo(2);
	}

	@Test
	void invalidResolutionsAreRejected() throws Exception {
		String id = idOf(importText(token, ROUTE));
		resolve(token, id, 5, Map.of("resolution", "FIXED"))
			.andExpect(status().isBadRequest())
			.andExpect(jsonPath("$.field").value("fields"));
		resolve(token, id, 5, Map.of("resolution", "FIXED", "fields", Map.of("street", "Av. Brasil", "number", "5", "state", "XX")))
			.andExpect(status().isBadRequest())
			.andExpect(jsonPath("$.field").value("state"));
		resolve(token, id, 5, Map.of("resolution", "ACCEPTED", "fields", Map.of("street", "Av. Brasil", "number", "5")))
			.andExpect(status().isBadRequest());
		resolve(token, id, 99, Map.of("resolution", "ACCEPTED")).andExpect(status().isNotFound());
	}

	@Test
	void staleVersionIsAConflict() throws Exception {
		String id = idOf(importText(token, ROUTE));
		resolve(token, id, 4, Map.of("resolution", "ACCEPTED", "version", 0)).andExpect(status().isOk());
		resolve(token, id, 5, Map.of("resolution", "ACCEPTED", "version", 0))
			.andExpect(status().isConflict())
			.andExpect(jsonPath("$.code").value("VERSION_CONFLICT"));
	}

	@Test
	void sizeLimitsAreEnforced() throws Exception {
		importText(token, "   \n  \n").andExpect(status().isBadRequest()).andExpect(jsonPath("$.field").value("text"));
		importText(token, "Rua A, 1, Centro, Campinas - SP, 13010-000\n".repeat(501))
			.andExpect(status().isBadRequest()).andExpect(jsonPath("$.field").value("text"));
		importText(token, "Rua " + "x".repeat(400) + ", 1")
			.andExpect(status().isCreated())
			.andExpect(jsonPath("$.lines[0].issues[0].code").value("LINE_TOO_LONG"))
			.andExpect(jsonPath("$.lines[0].raw").value(org.hamcrest.Matchers.hasLength(300)));
		mvc.perform(post("/api/v1/imports").header("Authorization", bearer(token)).contentType(MediaType.APPLICATION_JSON)
			.content("{\"source\":\"CSV\",\"text\":\"x\"}"))
			.andExpect(status().isBadRequest()).andExpect(jsonPath("$.field").value("source"));
	}

	/** BOLA: o lote (com endereços de terceiros) é invisível para outro usuário. */
	@Test
	void anotherUserCannotReadOrChangeTheBatch() throws Exception {
		String id = idOf(importText(token, ROUTE));
		String intruder = TestUsers.newUserToken(mvc);
		mvc.perform(get("/api/v1/imports/" + id).header("Authorization", bearer(intruder)))
			.andExpect(status().isNotFound())
			.andExpect(jsonPath("$.code").value("NOT_FOUND"));
		resolve(intruder, id, 1, Map.of("resolution", "IGNORED")).andExpect(status().isNotFound());
		mvc.perform(get("/api/v1/imports/" + id).header("Authorization", bearer(token)))
			.andExpect(jsonPath("$.lines[0].status").value("OK"))
			.andExpect(jsonPath("$.lines[*].resolution", not(hasItem("IGNORED"))));
	}

	private ResultActions importText(String accessToken, String text) throws Exception {
		return mvc.perform(post("/api/v1/imports").header("Authorization", bearer(accessToken))
			.contentType(MediaType.APPLICATION_JSON)
			.content(json.writeValueAsString(Map.of("source", "PASTE", "text", text))));
	}

	private ResultActions resolve(String accessToken, String id, int lineNo, Map<String, Object> body) throws Exception {
		return mvc.perform(put("/api/v1/imports/" + id + "/lines/" + lineNo).header("Authorization", bearer(accessToken))
			.contentType(MediaType.APPLICATION_JSON)
			.content(json.writeValueAsString(body)));
	}

	private static String idOf(ResultActions result) throws Exception {
		return JsonPath.read(result.andReturn().getResponse().getContentAsString(), "$.id");
	}

}
