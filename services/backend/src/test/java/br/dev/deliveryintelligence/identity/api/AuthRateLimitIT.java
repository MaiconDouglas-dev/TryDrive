package br.dev.deliveryintelligence.identity.api;

import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.test.web.servlet.MockMvc;

import br.dev.deliveryintelligence.TestcontainersConfiguration;

@SpringBootTest(properties = "di.identity.rate-limit.requests-per-ip=3")
@AutoConfigureMockMvc
@Import(TestcontainersConfiguration.class)
class AuthRateLimitIT {

	@Autowired
	MockMvc mvc;

	@Test
	void authEndpointsAreThrottledPerIp() throws Exception {
		var api = new AuthApi(mvc);
		for (int i = 0; i < 3; i++) {
			api.login("x" + i + "@example.com", "qualquer-senha").andExpect(status().isUnauthorized());
		}
		api.login("y@example.com", "qualquer-senha")
			.andExpect(status().isTooManyRequests())
			.andExpect(header().exists("Retry-After"))
			.andExpect(jsonPath("$.code").value("RATE_LIMITED"));
	}

}
