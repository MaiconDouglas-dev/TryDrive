package br.dev.deliveryintelligence.geocoding.infra;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.util.List;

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
 * Ciclos 2.5.2–2.5.3 (CTO REVIEW 005, Missões 2–4): geocodificação na importação, revisão de candidatos, pino manual
 * validado, memória privada e confirmação geográfica de agrupamentos — com localização OBRIGATÓRIA. Base geográfica
 * fictícia (mesma do CnefeGeocoderIT) e motor viário dublê; nenhum endereço real.
 */
@SpringBootTest(properties = { "di.imports.location.required=true", "di.identity.rate-limit.requests-per-ip=100000" })
@AutoConfigureMockMvc
@Import({ TestcontainersConfiguration.class, FakeRoutingConfiguration.class })
class ImportGeocodingIT {

	static final String ALFA_438 = "R. Dr. Alfa Beta Ficticia, 438, Jardim Um, Campinas - SP, 13000-001";

	@Autowired
	MockMvc mvc;

	@Autowired
	JdbcTemplate jdbc;

	@Autowired
	ImportGeocodingWorker worker;

	@Autowired
	CnefeGeocoder geocoder;

	@Autowired
	br.dev.deliveryintelligence.addresses.ImportGeocoding imports;

	String token;

	@BeforeEach
	void setUp() throws Exception {
		CnefeGeocoderIT.loadFixtures(jdbc);
		geocoder.refreshProvenance();
		Control.reset();
		token = TestUsers.newUserToken(mvc);
	}

	ResultActions call(String tk, String method, String path, String body) throws Exception {
		var req = switch (method) {
			case "POST" -> post(path);
			case "PUT" -> put(path);
			case "DELETE" -> delete(path);
			default -> get(path);
		};
		req.header("Authorization", "Bearer " + tk);
		if (body != null) {
			req.contentType(MediaType.APPLICATION_JSON).content(body);
		}
		return mvc.perform(req);
	}

	String importText(String tk, String... lines) throws Exception {
		String text = String.join("\\n", lines);
		String body = call(tk, "POST", "/api/v1/imports", "{\"source\":\"PASTE\",\"text\":\"" + text + "\"}")
			.andExpect(status().isCreated()).andReturn().getResponse().getContentAsString();
		return JsonPath.read(body, "$.id");
	}

	String batch(String tk, String id) throws Exception {
		return call(tk, "GET", "/api/v1/imports/" + id, null).andExpect(status().isOk()).andReturn().getResponse()
			.getContentAsString();
	}

	@Test
	void linesAreGeocodedAsynchronouslyWithCandidatesAndProvenance() throws Exception {
		String id = importText(token, ALFA_438, "Rua Gama Ficticia, 10, Campinas - SP", "Rua Inexistente Zzz, 5, Campinas - SP");
		String before = batch(token, id);
		assertThat(JsonPath.<String>read(before, "$.lines[0].geo.status")).isEqualTo("PENDING");
		assertThat(JsonPath.<List<String>>read(before, "$.blockers")).contains("LOCATION_PENDING");

		assertThat(worker.drain()).isEqualTo(3);
		String after = batch(token, id);
		assertThat(JsonPath.<String>read(after, "$.lines[0].geo.status")).isEqualTo("LOCATED");
		assertThat(JsonPath.<String>read(after, "$.lines[0].geo.location.source")).isEqualTo("GEOCODER");
		assertThat(JsonPath.<String>read(after, "$.lines[0].geo.location.precision")).isEqualTo("ROOFTOP");
		assertThat(JsonPath.<String>read(after, "$.lines[0].geo.provider")).isEqualTo("IBGE_CNEFE_2022");
		assertThat(JsonPath.<String>read(after, "$.lines[0].geo.dataset")).contains("3509502:");
		assertThat(JsonPath.<String>read(after, "$.lines[1].geo.status")).isEqualTo("AMBIGUOUS");
		assertThat(JsonPath.<List<?>>read(after, "$.lines[1].geo.candidates")).hasSize(2);
		assertThat(JsonPath.<Object>read(after, "$.lines[1].geo.location")).isNull(); // ambíguo nunca escolhe sozinho
		assertThat(JsonPath.<String>read(after, "$.lines[2].geo.status")).isEqualTo("NOT_FOUND");
		assertThat(JsonPath.<Boolean>read(after, "$.readyToCommit")).isFalse();
	}

	@Test
	void choosingACandidateResolvesTheLine() throws Exception {
		String id = importText(token, "Rua Gama Ficticia, 10, Campinas - SP");
		worker.drain();
		String b = batch(token, id);
		long version = ((Number) JsonPath.read(b, "$.version")).longValue();
		call(token, "PUT", "/api/v1/imports/" + id + "/lines/1/location",
				"{\"candidateRank\":1,\"version\":" + version + "}")
			.andExpect(status().isOk())
			.andExpect(jsonPath("$.location.geoStatus").value("LOCATED"))
			.andExpect(jsonPath("$.location.source").value("CANDIDATE"));
		String after = batch(token, id);
		assertThat(JsonPath.<Boolean>read(after, "$.readyToCommit")).isTrue();
		assertThat(JsonPath.<Number>read(after, "$.lines[0].geo.location.lat").doubleValue())
			.isEqualTo(JsonPath.<Number>read(b, "$.lines[0].geo.candidates[1].lat").doubleValue());
	}

	@Test
	void correctingTheAddressDropsTheOldCoordinates() throws Exception {
		String id = importText(token, ALFA_438);
		worker.drain();
		assertThat(JsonPath.<String>read(batch(token, id), "$.lines[0].geo.status")).isEqualTo("LOCATED");
		call(token, "PUT", "/api/v1/imports/" + id + "/lines/1", """
				{"resolution":"FIXED","fields":{"street":"Rua Doutor Alfa Beta Ficticia","number":"442",
				 "district":"Jardim Um","city":"Campinas","state":"SP","postalCode":"13000001"}}""")
			.andExpect(status().isOk());
		String reset = batch(token, id);
		assertThat(JsonPath.<String>read(reset, "$.lines[0].geo.status")).isEqualTo("PENDING");
		assertThat(JsonPath.<Object>read(reset, "$.lines[0].geo.location")).isNull();
		assertThat(JsonPath.<List<?>>read(reset, "$.lines[0].geo.candidates")).isEmpty();
		worker.drain();
		String regeo = batch(token, id);
		assertThat(JsonPath.<Integer>read(regeo, "$.lines[0].geo.candidates[0].matchedNumber")).isEqualTo(442);
	}

	@Test
	void unavailableBaseKeepsTheLineQueuedWithAnErrorCode() throws Exception {
		jdbc.update("DELETE FROM geo.cnefe_load"); // base "não carregada"
		geocoder.refreshProvenance();
		String id = importText(token, ALFA_438);
		jdbc.update("UPDATE import_line SET geo_claimed_at = NULL"); // sem esperar o intervalo
		worker.runOnce();
		String b = batch(token, id);
		assertThat(JsonPath.<String>read(b, "$.lines[0].geo.status")).isEqualTo("PENDING");
		assertThat(JsonPath.<String>read(b, "$.lines[0].geo.error")).isIn("GEOCODER_NOT_LOADED");
		assertThat(JsonPath.<Integer>read(b, "$.lines[0].geo.attempts")).isEqualTo(1);
	}

	/** CTO REVIEW 006, Missão 2: esgotadas as tentativas, a linha vai para FAILED (não fica PENDING para sempre). */
	@Test
	void exhaustedAttemptsEndInFailedAndCanBeRetriedOrResolvedManually() throws Exception {
		jdbc.update("DELETE FROM geo.cnefe_load"); // base fora do ar
		geocoder.refreshProvenance();
		String id = importText(token, ALFA_438, ALFA_438.replace("438", "440"));
		jdbc.update("UPDATE import_line SET geo_attempts = 9, geo_claimed_at = NULL"); // última tentativa (padrão 10)
		worker.runOnce();
		String b = batch(token, id);
		assertThat(JsonPath.<String>read(b, "$.lines[0].geo.status")).isEqualTo("FAILED");
		assertThat(JsonPath.<String>read(b, "$.lines[0].geo.error")).isEqualTo("GEOCODER_NOT_LOADED");
		assertThat(JsonPath.<Integer>read(b, "$.lines[0].geo.attempts")).isEqualTo(10);
		assertThat(JsonPath.<List<String>>read(b, "$.blockers")).contains("LOCATION_PENDING");

		// base de volta: nova tentativa explícita do lote reabre só as que falharam
		CnefeGeocoderIT.loadFixtures(jdbc);
		geocoder.refreshProvenance();
		call(token, "POST", "/api/v1/imports/" + id + "/geocoding/retry", null).andExpect(status().isOk())
			.andExpect(jsonPath("$.lines[0].geo.status").value("PENDING"))
			.andExpect(jsonPath("$.lines[0].geo.attempts").value(0));
		worker.runOnce();
		assertThat(JsonPath.<String>read(batch(token, id), "$.lines[0].geo.status")).isEqualTo("LOCATED");

		// resolução manual direto de FAILED
		jdbc.update("UPDATE import_line SET geo_status = 'FAILED', geo_lat = NULL, geo_lng = NULL WHERE line_no = 2");
		call(token, "PUT", "/api/v1/imports/" + id + "/lines/2/location", "{\"lat\":-22.8801,\"lng\":-47.1101}")
			.andExpect(status().isOk()).andExpect(jsonPath("$.location.geoStatus").value("MANUAL"));

		// lote alheio: 404
		call(TestUsers.newUserToken(mvc), "POST", "/api/v1/imports/" + id + "/geocoding/retry", null)
			.andExpect(status().isNotFound());
	}

	@Test
	void linesAlreadyPastTheLimitAreMovedToFailed() throws Exception {
		String id = importText(token, ALFA_438);
		jdbc.update("UPDATE import_line SET geo_attempts = 10, geo_claimed_at = NULL, geo_error = 'GEOCODER_UNAVAILABLE'");
		worker.runOnce();
		assertThat(JsonPath.<String>read(batch(token, id), "$.lines[0].geo.status")).isEqualTo("FAILED");
	}

	/** Uma tentativa antiga (reivindicação vencida e retomada por outro worker) não sobrescreve a atual. */
	@Test
	void resultOfAnOldClaimIsDiscarded() throws Exception {
		importText(token, ALFA_438);
		var first = imports.claim(10, java.time.Duration.ofMinutes(2), 10).get(0);
		jdbc.update("UPDATE import_line SET geo_claimed_at = now() - interval '1 hour'"); // worker 1 "morreu"
		var second = imports.claim(10, java.time.Duration.ofMinutes(2), 10).get(0);
		assertThat(second.lineId()).isEqualTo(first.lineId());
		var outcome = new br.dev.deliveryintelligence.addresses.ImportGeocoding.Outcome(
				br.dev.deliveryintelligence.addresses.ImportGeocoding.Status.NOT_FOUND, List.of(), "test", "v", null,
				List.of());
		assertThat(imports.record(first.lineId(), first.inputKey(), first.claimedAt(), outcome)).isFalse();
		assertThat(imports.retryLater(first.lineId(), first.inputKey(), first.claimedAt(), "X", 10)).isFalse();
		assertThat(imports.record(second.lineId(), second.inputKey(), second.claimedAt(), outcome)).isTrue();
	}

	@Test
	void manualPinIsValidatedForCoverageAndRoadAccess() throws Exception {
		String id = importText(token, "Rua Inexistente Zzz, 5, Campinas - SP");
		worker.drain();
		String path = "/api/v1/imports/" + id + "/lines/1/location";
		call(token, "PUT", path, "{\"lat\":-15.79,\"lng\":-47.88}") // Brasília: fora da base
			.andExpect(status().isUnprocessableContent())
			.andExpect(jsonPath("$.code").value("OUTSIDE_COVERAGE"));
		Control.snapMeters.set(400.0);
		call(token, "PUT", path, "{\"lat\":-22.8801,\"lng\":-47.1101}")
			.andExpect(status().isUnprocessableContent())
			.andExpect(jsonPath("$.code").value("LOCATION_NOT_ROUTABLE"))
			.andExpect(jsonPath("$.snapMeters").value(400));
		Control.snapMeters.set(5.0);
		Control.unavailable = true;
		call(token, "PUT", path, "{\"lat\":-22.8801,\"lng\":-47.1101}")
			.andExpect(status().isServiceUnavailable())
			.andExpect(jsonPath("$.code").value("ROUTING_UNAVAILABLE"));
		Control.unavailable = false;
		Control.snapMeters.set(80.0);
		call(token, "PUT", path, "{\"lat\":-22.8801,\"lng\":-47.1101,\"entrance\":\"Portão azul\"}")
			.andExpect(status().isOk())
			.andExpect(jsonPath("$.location.geoStatus").value("MANUAL"))
			.andExpect(jsonPath("$.warnings[0]").value("SNAP_FLAG"));
		String b = batch(token, id);
		assertThat(JsonPath.<String>read(b, "$.lines[0].geo.location.entrance")).isEqualTo("Portão azul");
		assertThat(JsonPath.<Boolean>read(b, "$.readyToCommit")).isTrue();
	}

	@Test
	void rememberedLocationIsPrivateReusedAndDeletable() throws Exception {
		String first = importText(token, "Rua Gama Ficticia, 10, Vila Sul, Campinas - SP, 13000-020");
		worker.drain();
		call(token, "PUT", "/api/v1/imports/" + first + "/lines/1/location",
				"{\"lat\":-22.8601,\"lng\":-47.0501,\"entrance\":\"Fundos\",\"remember\":true}")
			.andExpect(status().isOk())
			.andExpect(jsonPath("$.location.remembered").value(true));

		String second = importText(token, "Rua Gama Ficticia, 10, Vila Sul, Campinas - SP, 13000-020");
		worker.drain();
		String b = batch(token, second);
		assertThat(JsonPath.<String>read(b, "$.lines[0].geo.status")).isEqualTo("LOCATED");
		assertThat(JsonPath.<String>read(b, "$.lines[0].geo.location.source")).isEqualTo("MEMORY");
		assertThat(JsonPath.<String>read(b, "$.lines[0].geo.location.entrance")).isEqualTo("Fundos");

		// outro usuário, mesmo endereço: não vê a memória de ninguém
		String other = TestUsers.newUserToken(mvc);
		String otherBatch = importText(other, "Rua Gama Ficticia, 10, Vila Sul, Campinas - SP, 13000-020");
		worker.drain();
		assertThat(batch(other, otherBatch)).doesNotContain("FROM_USER_MEMORY").doesNotContain("USER_MEMORY");
		call(other, "GET", "/api/v1/address-memory", null).andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(0));

		String memories = call(token, "GET", "/api/v1/address-memory", null).andExpect(status().isOk()).andReturn()
			.getResponse().getContentAsString();
		String memoryId = JsonPath.read(memories, "$[0].id");
		call(other, "DELETE", "/api/v1/address-memory/" + memoryId, null).andExpect(status().isNotFound());
		call(token, "DELETE", "/api/v1/address-memory/" + memoryId, null).andExpect(status().isNoContent());
		String third = importText(token, "Rua Gama Ficticia, 10, Vila Sul, Campinas - SP, 13000-020");
		worker.drain();
		assertThat(batch(token, third)).doesNotContain("FROM_USER_MEMORY");
	}

	/**
	 * CTO REVIEW 006, Missão 3: memória que pode ser de outro lugar (sem CEP: rua homônima em outro bairro; entrada
	 * diferente do mesmo imóvel) é só sugerida, nunca aplicada sozinha.
	 */
	@Test
	void ambiguousMemoryIsOnlySuggested() throws Exception {
		String noCep = "Rua Gama Ficticia, 10, Campinas - SP"; // existe na Vila Norte e na Vila Sul
		String first = importText(token, noCep);
		worker.drain();
		call(token, "PUT", "/api/v1/imports/" + first + "/lines/1/location",
				"{\"lat\":-22.8501,\"lng\":-47.0501,\"remember\":true}").andExpect(status().isOk());
		String second = importText(token, noCep);
		worker.drain();
		String again = batch(token, second);
		assertThat(JsonPath.<String>read(again, "$.lines[0].geo.status")).isEqualTo("NEEDS_REVIEW");
		assertThat(JsonPath.<String>read(again, "$.lines[0].geo.candidates[0].provider")).isEqualTo("USER_MEMORY");
		assertThat(JsonPath.<List<String>>read(again, "$.lines[0].geo.candidates[0].reasons"))
			.contains("MEMORY_NEEDS_CONFIRMATION", "NO_POSTAL_CODE");

		// mesmo prédio, outra entrada: sugerida; mesma entrada: aplicada
		String blocoA = "Rua Gama Ficticia, 10 - Bloco A - Vila Sul, Campinas - SP, 13000-020";
		String a = importText(token, blocoA);
		worker.drain();
		call(token, "PUT", "/api/v1/imports/" + a + "/lines/1/location",
				"{\"lat\":-22.8771,\"lng\":-47.0501,\"entrance\":\"Portão 2\",\"remember\":true}").andExpect(status().isOk());
		String b = importText(token, blocoA.replace("Bloco A", "Bloco B"));
		worker.drain();
		String bb = batch(token, b);
		assertThat(JsonPath.<String>read(bb, "$.lines[0].geo.status")).isEqualTo("NEEDS_REVIEW");
		assertThat(JsonPath.<List<String>>read(bb, "$.lines[0].geo.candidates[0].reasons")).contains("COMPLEMENT_DIFFERS");
		String same = importText(token, blocoA);
		worker.drain();
		assertThat(JsonPath.<String>read(batch(token, same), "$.lines[0].geo.location.source")).isEqualTo("MEMORY");
	}

	@Test
	void sameBuildingIsGeoConfirmedAndAllParcelsArePreserved() throws Exception {
		String id = importText(token, "#BR001 " + ALFA_438, "#BR002 R. Dr. Alfa Beta Ficticia, 438, Apto 2, Jardim Um, Campinas - SP, 13000-001",
				"#BR003 R. Dr. Alfa Beta Ficticia, 436, Jardim Um, Campinas - SP, 13000-001");
		worker.drain();
		String b = batch(token, id);
		assertThat(JsonPath.<List<String>>read(b, "$.stopGroups[?(@.lineNos.length() == 2)].basis")).containsExactly("GEO_CONFIRMED");
		assertThat(JsonPath.<Boolean>read(b, "$.readyToCommit")).isTrue();
		String route = JsonPath.read(call(token, "POST", "/api/v1/routes", "{\"serviceDate\":\"2026-12-20\"}")
			.andReturn().getResponse().getContentAsString(), "$.id");
		String committed = TestCommits.commit(mvc, token, route, id)
			.andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
		assertThat(JsonPath.<Integer>read(committed, "$.parcelsCreated")).isEqualTo(3);
		assertThat(JsonPath.<Integer>read(committed, "$.stopsCreated")).isEqualTo(2);
		assertThat(JsonPath.<List<String>>read(committed, "$.route.stops[*].groupingBasis")).contains("GEO_CONFIRMED");
		assertThat(JsonPath.<List<Object>>read(committed, "$.route.stops[*].location.lat")).hasSize(2).doesNotContainNull();
	}

	@Test
	void textualGroupWithoutGeographicEvidenceNeedsAnExplicitDecision() throws Exception {
		// mesmo texto, mas o usuário escolheu candidatos a ~3 km um do outro: proximidade não confirma
		String id = importText(token, "#BR001 Rua Gama Ficticia, 10, Campinas - SP", "#BR002 Rua Gama Ficticia, 10, Campinas - SP");
		worker.drain();
		call(token, "PUT", "/api/v1/imports/" + id + "/lines/1/location", "{\"candidateRank\":0}").andExpect(status().isOk());
		call(token, "PUT", "/api/v1/imports/" + id + "/lines/2/location", "{\"candidateRank\":1}").andExpect(status().isOk());
		String b = batch(token, id);
		assertThat(JsonPath.<List<String>>read(b, "$.stopGroups[*].basis")).containsExactly("NEEDS_CONFIRMATION");
		assertThat(JsonPath.<List<String>>read(b, "$.blockers")).containsExactly("GROUP_NOT_CONFIRMED");

		// separar a linha 2: viram duas paradas, nada some
		call(token, "PUT", "/api/v1/imports/" + id + "/lines/2", "{\"resolution\":\"ACCEPTED\",\"standalone\":true}")
			.andExpect(status().isOk());
		String split = batch(token, id);
		assertThat(JsonPath.<List<String>>read(split, "$.blockers")).isEmpty();
		String route = JsonPath.read(call(token, "POST", "/api/v1/routes", "{\"serviceDate\":\"2026-12-20\"}")
			.andReturn().getResponse().getContentAsString(), "$.id");
		String committed = TestCommits.commit(mvc, token, route, id)
			.andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
		assertThat(JsonPath.<Integer>read(committed, "$.parcelsCreated")).isEqualTo(2);
		assertThat(JsonPath.<Integer>read(committed, "$.stopsCreated")).isEqualTo(2);
	}

	@Test
	void userCanConfirmAGroupExplicitly() throws Exception {
		String id = importText(token, "#BR001 Rua Gama Ficticia, 10, Campinas - SP", "#BR002 Rua Gama Ficticia, 10, Campinas - SP");
		worker.drain();
		call(token, "PUT", "/api/v1/imports/" + id + "/lines/1/location", "{\"candidateRank\":0}").andExpect(status().isOk());
		call(token, "PUT", "/api/v1/imports/" + id + "/lines/2/location", "{\"candidateRank\":1}").andExpect(status().isOk());
		for (int line : new int[] { 1, 2 }) {
			call(token, "PUT", "/api/v1/imports/" + id + "/lines/" + line, "{\"resolution\":\"ACCEPTED\",\"confirmGroup\":true}")
				.andExpect(status().isOk());
		}
		String b = batch(token, id);
		assertThat(JsonPath.<List<String>>read(b, "$.stopGroups[*].basis")).containsExactly("USER_CONFIRMED");
		assertThat(JsonPath.<Boolean>read(b, "$.readyToCommit")).isTrue();
	}

	@Test
	void laterImportOnlyJoinsAnExistingStopWhenTheLocationMatches() throws Exception {
		String route = JsonPath.read(call(token, "POST", "/api/v1/routes", "{\"serviceDate\":\"2026-12-20\"}")
			.andReturn().getResponse().getContentAsString(), "$.id");
		String a = importText(token, "#BR001 Rua Gama Ficticia, 10, Campinas - SP");
		worker.drain();
		call(token, "PUT", "/api/v1/imports/" + a + "/lines/1/location", "{\"candidateRank\":0}").andExpect(status().isOk());
		TestCommits.commit(mvc, token, route, a).andExpect(status().isOk());

		String b = importText(token, "#BR002 Rua Gama Ficticia, 10, Campinas - SP");
		worker.drain();
		call(token, "PUT", "/api/v1/imports/" + b + "/lines/1/location", "{\"candidateRank\":1}").andExpect(status().isOk());
		String committed = TestCommits.commit(mvc, token, route, b)
			.andExpect(status().isOk()).andReturn().getResponse().getContentAsString();
		// mesma chave de texto, outro lugar: parada nova, sem fusão silenciosa
		assertThat(JsonPath.<Integer>read(committed, "$.stopsCreated")).isEqualTo(1);
		assertThat(JsonPath.<Integer>read(committed, "$.mergedIntoExistingStops")).isEqualTo(0);
		assertThat(JsonPath.<Integer>read(committed, "$.route.progress.parcels")).isEqualTo(2);
	}

	@Test
	void commitIsRefusedWhileLocationsArePending() throws Exception {
		String id = importText(token, "Rua Inexistente Zzz, 5, Campinas - SP");
		worker.drain();
		String route = JsonPath.read(call(token, "POST", "/api/v1/routes", "{\"serviceDate\":\"2026-12-20\"}")
			.andReturn().getResponse().getContentAsString(), "$.id");
		TestCommits.commit(mvc, token, route, id)
			.andExpect(status().isConflict())
			.andExpect(jsonPath("$.code").value("IMPORT_NOT_READY"))
			.andExpect(jsonPath("$.blockers[0]").value("LOCATION_PENDING"));
		call(token, "PUT", "/api/v1/imports/" + id + "/lines/1", "{\"resolution\":\"IGNORED\"}").andExpect(status().isOk());
		assertThat(JsonPath.<String>read(batch(token, id), "$.lines[0].geo.status")).isEqualTo("IGNORED");
	}

	/**
	 * ADR-0011 com localização obrigatória: o worker muda as linhas sem mudar a versão do lote. V recusada por não estar
	 * pronta continua valendo quando o ponto chega; V já corrigida em outro aparelho não vale, mesmo pronta.
	 */
	@Test
	void reviewedVersionHoldsWhileTheWorkerLocatesLines() throws Exception {
		String id = importText(token, ALFA_438, "Rua Gama Ficticia, 10, Campinas - SP");
		String route = JsonPath.read(call(token, "POST", "/api/v1/routes", "{\"serviceDate\":\"2026-12-20\"}")
			.andReturn().getResponse().getContentAsString(), "$.id");
		long reviewed = version(id);
		String key = TestCommits.newKey();
		TestCommits.commit(mvc, token, route, id, "REJECT", reviewed, key).andExpect(status().isConflict())
			.andExpect(jsonPath("$.code").value("IMPORT_NOT_READY"));
		worker.drain();
		assertThat(version(id)).as("o worker não muda a versão").isEqualTo(reviewed);

		call(token, "PUT", "/api/v1/imports/" + id + "/lines/2/location", "{\"candidateRank\":0}").andExpect(status().isOk());
		assertThat(JsonPath.<Boolean>read(batch(token, id), "$.readyToCommit")).isTrue();
		TestCommits.commit(mvc, token, route, id, "REJECT", reviewed, key).andExpect(status().isConflict())
			.andExpect(jsonPath("$.code").value("VERSION_CONFLICT"));
		TestCommits.commit(mvc, token, route, id, "REJECT", version(id), key).andExpect(status().isOk());
	}

	/** Recuperação antes de o worker terminar: V encerrada, e o ponto que chega depois não a traz de volta. */
	@Test
	void locationArrivingAfterTheRecoveryDoesNotReviveTheOldVersion() throws Exception {
		String id = importText(token, ALFA_438);
		String route = JsonPath.read(call(token, "POST", "/api/v1/routes", "{\"serviceDate\":\"2026-12-20\"}")
			.andReturn().getResponse().getContentAsString(), "$.id");
		long reviewed = version(id);
		String key = TestCommits.newKey();
		mvc.perform(post("/api/v1/imports/" + id + "/commit-recovery").header("Authorization", "Bearer " + token)
			.header("Idempotency-Key", key).contentType(MediaType.APPLICATION_JSON)
			.content("{\"routeId\":\"%s\",\"version\":%d,\"onDuplicateParcel\":\"REJECT\"}".formatted(route, reviewed)))
			.andExpect(status().isOk()).andExpect(jsonPath("$.outcome").value("NOT_APPLIED"));
		worker.drain();
		assertThat(JsonPath.<Boolean>read(batch(token, id), "$.readyToCommit")).isTrue();
		TestCommits.commit(mvc, token, route, id, "REJECT", reviewed, key).andExpect(status().isConflict())
			.andExpect(jsonPath("$.code").value("VERSION_CONFLICT"));
		TestCommits.commit(mvc, token, route, id, "REJECT", reviewed + 1, TestCommits.newKey()).andExpect(status().isOk());
	}

	private long version(String id) throws Exception {
		return JsonPath.<Number>read(batch(token, id), "$.version").longValue();
	}

	@Test
	void otherUsersCannotTouchLocations() throws Exception {
		String id = importText(token, "Rua Gama Ficticia, 10, Campinas - SP");
		worker.drain();
		String intruder = TestUsers.newUserToken(mvc);
		call(intruder, "PUT", "/api/v1/imports/" + id + "/lines/1/location", "{\"candidateRank\":0}")
			.andExpect(status().isNotFound());
		call(intruder, "PUT", "/api/v1/imports/" + id + "/lines/1/location", "{\"lat\":-15.79,\"lng\":-47.88}")
			.andExpect(status().isNotFound()); // dono antes da cobertura: nunca 422 para linha alheia
		assertThat(JsonPath.<String>read(batch(token, id), "$.lines[0].geo.status")).isEqualTo("AMBIGUOUS");
	}

}
