package br.dev.deliveryintelligence;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.util.UUID;

import com.jayway.jsonpath.JsonPath;

import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;

/** Cria um usuário real pela API e devolve o access token, para testes de endpoints autenticados. */
public final class TestUsers {

	private TestUsers() {
	}

	public static String newUserToken(MockMvc mvc) throws Exception {
		String email = "u-" + UUID.randomUUID() + "@example.com";
		String credentials = "{\"email\":\"%s\",\"password\":\"rota-segura-2026\"}".formatted(email);
		mvc.perform(post("/api/v1/auth/register").contentType(MediaType.APPLICATION_JSON).content(credentials))
			.andExpect(status().isCreated());
		String body = mvc.perform(post("/api/v1/auth/login").contentType(MediaType.APPLICATION_JSON).content(credentials))
			.andExpect(status().isOk())
			.andReturn().getResponse().getContentAsString();
		return JsonPath.read(body, "$.accessToken");
	}

	public static String bearer(String token) {
		return "Bearer " + token;
	}

}
