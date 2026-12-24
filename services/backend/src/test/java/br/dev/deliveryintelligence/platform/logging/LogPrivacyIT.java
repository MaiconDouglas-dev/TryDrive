package br.dev.deliveryintelligence.platform.logging;

import static br.dev.deliveryintelligence.TestUsers.bearer;
import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.util.List;
import java.util.UUID;

import com.jayway.jsonpath.JsonPath;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.system.CapturedOutput;
import org.springframework.boot.test.system.OutputCaptureExtension;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;

import br.dev.deliveryintelligence.TestCommits;
import br.dev.deliveryintelligence.TestcontainersConfiguration;

/**
 * US-1002: o fluxo completo (cadastro → login → refresh → importação → rota → entregas, incluindo erros) não deixa
 * e-mail, senha, tokens, endereços, CEPs ou ids de encomenda na saída de log. E a máscara está ligada de fato.
 */
@SpringBootTest(properties = "di.identity.rate-limit.requests-per-ip=100000")
@AutoConfigureMockMvc
@Import(TestcontainersConfiguration.class)
@ExtendWith(OutputCaptureExtension.class)
class LogPrivacyIT {

	@Autowired
	MockMvc mvc;

	@Test
	void fullFlowLeavesNoPersonalDataInLogs(CapturedOutput output) throws Exception {
		String email = "privacidade-" + UUID.randomUUID() + "@example.com";
		String password = "Senha-Unica-" + UUID.randomUUID();
		String street = "Rua Testemunha Sigilosa";
		String parcelId = "BR" + (100_000_000 + (int) (Math.random() * 899_999_999)) + "BR";
		String cep = "13099-123";

		String credentials = "{\"email\":\"%s\",\"password\":\"%s\"}".formatted(email, password);
		post(null, "/api/v1/auth/register", credentials).andExpect(status().isCreated());
		post(null, "/api/v1/auth/login", "{\"email\":\"%s\",\"password\":\"errada-123456\"}".formatted(email))
			.andExpect(status().isUnauthorized());
		String login = post(null, "/api/v1/auth/login", credentials).andReturn().getResponse().getContentAsString();
		String access = JsonPath.read(login, "$.accessToken");
		String refresh = JsonPath.read(login, "$.refreshToken");
		String refreshed = post(null, "/api/v1/auth/refresh", "{\"refreshToken\":\"%s\"}".formatted(refresh))
			.andReturn().getResponse().getContentAsString();
		post(null, "/api/v1/auth/refresh", "{\"refreshToken\":\"%s\"}".formatted(refresh)); // reuso: gera WARN
		// O reuso revoga a família inteira e, desde o ciclo 3.1.4, também derruba o access token dela: entra de novo.
		access = JsonPath.read(post(null, "/api/v1/auth/login", credentials).andReturn().getResponse()
			.getContentAsString(), "$.accessToken");

		String batch = JsonPath.read(post(access, "/api/v1/imports",
				"{\"source\":\"PASTE\",\"text\":\"#%s %s, 77, Centro, Campinas - SP, %s\"}".formatted(parcelId, street, cep))
			.andReturn().getResponse().getContentAsString(), "$.id");
		String route = JsonPath.read(post(access, "/api/v1/routes", "{\"serviceDate\":\"2026-12-20\"}")
			.andReturn().getResponse().getContentAsString(), "$.id");
		String commit = TestCommits.commit(mvc, access, route, batch)
			.andReturn().getResponse().getContentAsString();
		String parcel = JsonPath.read(commit, "$.route.stops[0].parcels[0].id");
		post(access, "/api/v1/parcels/" + parcel + "/transitions", "{\"to\":\"EN_ROUTE\"}");
		post(access, "/api/v1/parcels/" + parcel + "/transitions", "{\"to\":\"DELIVERED\"}"); // inválida: 409

		// Um log descuidado de propósito: a máscara precisa pegar.
		LoggerFactory.getLogger("teste.descuidado").warn("vazamento? email={} token={} cep={}", email, access, cep);

		String logs = output.getAll();
		List<String> secrets = List.of(email, password, access, refresh, JsonPath.read(refreshed, "$.refreshToken"),
				street, parcelId, cep);
		for (String secret : secrets) {
			assertThat(logs).as("dado sensível no log").doesNotContain(secret);
		}
		assertThat(logs).contains("vazamento? email=[EMAIL] token=[JWT] cep=[CEP]");
		assertThat(logs).contains("identity.refresh_token_reuse_detected");
	}

	private org.springframework.test.web.servlet.ResultActions post(String token, String path, String body) throws Exception {
		var builder = org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post(path);
		if (token != null) {
			builder.header("Authorization", bearer(token));
		}
		if (body != null) {
			builder.contentType(MediaType.APPLICATION_JSON).content(body);
		}
		return mvc.perform(builder);
	}

}
