package br.dev.deliveryintelligence.identity.api;

import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Import;
import org.springframework.context.annotation.Primary;
import org.springframework.test.web.servlet.MockMvc;

import br.dev.deliveryintelligence.MutableClock;
import br.dev.deliveryintelligence.TestcontainersConfiguration;

@SpringBootTest(properties = "di.identity.rate-limit.requests-per-ip=100000")
@AutoConfigureMockMvc
@Import({ TestcontainersConfiguration.class, RefreshExpiryIT.ClockConfig.class })
class RefreshExpiryIT {

	@TestConfiguration(proxyBeanMethods = false)
	static class ClockConfig {

		@Bean
		@Primary
		MutableClock mutableClock() {
			return new MutableClock(Instant.now());
		}

	}

	@Autowired
	MockMvc mvc;

	@Autowired
	MutableClock clock;

	@Autowired
	Clock injected;

	@Test
	void refreshTokenStopsWorkingAfterItsTtl() throws Exception {
		org.assertj.core.api.Assertions.assertThat(injected).isSameAs(clock);
		var api = new AuthApi(mvc);
		api.register("expira@example.com", "rota-segura-2026");
		var tokens = api.loginOk("expira@example.com", "rota-segura-2026");

		clock.advance(Duration.ofDays(30).plusSeconds(1));

		api.refresh(tokens.refresh()).andExpect(status().isUnauthorized());
	}

}
