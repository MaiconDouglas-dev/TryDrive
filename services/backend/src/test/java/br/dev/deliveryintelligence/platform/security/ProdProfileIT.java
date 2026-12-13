package br.dev.deliveryintelligence.platform.security;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.web.servlet.MockMvc;

import br.dev.deliveryintelligence.TestcontainersConfiguration;

/** O perfil prod não pode expor a documentação da API. A conexão real vem do Testcontainers. */
@SpringBootTest(properties = { "DB_URL=jdbc:postgresql://unused/unused", "DB_USERNAME=unused", "DB_PASSWORD=unused" })
@AutoConfigureMockMvc
@ActiveProfiles("prod")
@Import(TestcontainersConfiguration.class)
class ProdProfileIT {

	@Autowired
	MockMvc mvc;

	@Test
	void apiDocsAreNotServedInProduction() throws Exception {
		// Sem springdoc, a rota não existe e cai na regra "negar por padrão".
		mvc.perform(get("/v3/api-docs")).andExpect(status().is4xxClientError());
	}

	@Test
	void healthStillWorksInProduction() throws Exception {
		mvc.perform(get("/actuator/health")).andExpect(status().isOk());
	}

}
