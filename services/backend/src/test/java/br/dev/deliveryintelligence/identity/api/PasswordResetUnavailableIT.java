package br.dev.deliveryintelligence.identity.api;

import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import br.dev.deliveryintelligence.TestcontainersConfiguration;
import org.junit.jupiter.api.Test;

import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.test.web.servlet.MockMvc;

/** Sem provedor de e-mail (como em produção hoje): 503 explícito, nunca um falso "enviamos o e-mail". */
@SpringBootTest(properties = "di.identity.password-reset.mail-adapter=none")
@AutoConfigureMockMvc
@Import(TestcontainersConfiguration.class)
class PasswordResetUnavailableIT {

	@Autowired
	MockMvc mvc;

	@Test
	void forgotPasswordIsUnavailableWithoutMailProvider() throws Exception {
		new AuthApi(mvc).forgot("alguem@example.com")
			.andExpect(status().isServiceUnavailable())
			.andExpect(jsonPath("$.code").value("PASSWORD_RESET_UNAVAILABLE"));
	}

}
