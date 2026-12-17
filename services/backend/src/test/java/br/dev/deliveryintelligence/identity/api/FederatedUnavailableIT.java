package br.dev.deliveryintelligence.identity.api;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import br.dev.deliveryintelligence.TestcontainersConfiguration;
import org.junit.jupiter.api.Test;

import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;

/** Sem client ID configurado (situação atual: sem credenciais), o provedor fica desligado: 503, nada é aceito. */
@SpringBootTest
@AutoConfigureMockMvc
@Import(TestcontainersConfiguration.class)
class FederatedUnavailableIT {

	@Autowired
	MockMvc mvc;

	@Test
	void providersWithoutClientIdAreDisabled() throws Exception {
		for (String provider : new String[] { "google", "apple" }) {
			mvc.perform(post("/api/v1/auth/federated/" + provider).contentType(MediaType.APPLICATION_JSON)
				.content("{\"idToken\":\"x.y.z\",\"nonce\":\"n\"}"))
				.andExpect(status().isServiceUnavailable())
				.andExpect(jsonPath("$.code").value("FEDERATED_PROVIDER_UNAVAILABLE"));
		}
	}

}
