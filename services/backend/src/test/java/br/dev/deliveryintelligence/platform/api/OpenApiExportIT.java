package br.dev.deliveryintelligence.platform.api;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;

import java.nio.file.Files;
import java.nio.file.Path;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.test.web.servlet.MockMvc;

import br.dev.deliveryintelligence.TestcontainersConfiguration;

/**
 * A especificação OpenAPI (para o app Flutter, Fase 3) é gerada do código e cobre os endpoints da Fase 2. Com
 * {@code -Dopenapi.export=true} grava docs/api/openapi.json (versionado).
 */
@SpringBootTest
@AutoConfigureMockMvc
@Import(TestcontainersConfiguration.class)
class OpenApiExportIT {

	@Autowired
	MockMvc mvc;

	@Test
	void specCoversPhaseTwoEndpoints() throws Exception {
		String spec = mvc.perform(get("/v3/api-docs")).andReturn().getResponse().getContentAsString();
		assertThat(spec).contains("/api/v1/routes/{routeId}/optimizations", "/api/v1/imports/{id}/lines/{lineNo}/location",
				"/api/v1/address-memory", "/api/v1/auth/refresh");
		if (Boolean.getBoolean("openapi.export")) {
			Files.writeString(Path.of("../../docs/api/openapi.json"), spec);
		}
	}

}
