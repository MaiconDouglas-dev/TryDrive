package br.dev.deliveryintelligence.identity.api;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

import com.jayway.jsonpath.JsonPath;

import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;

/** Atalhos de teste para os endpoints de autenticação. */
final class AuthApi {

	private final MockMvc mvc;

	AuthApi(MockMvc mvc) {
		this.mvc = mvc;
	}

	ResultActions register(String email, String password) throws Exception {
		return postJson("/api/v1/auth/register", "{\"email\":\"%s\",\"password\":\"%s\"}".formatted(email, password));
	}

	ResultActions login(String email, String password) throws Exception {
		return postJson("/api/v1/auth/login",
				"{\"email\":\"%s\",\"password\":\"%s\",\"deviceLabel\":\"teste\"}".formatted(email, password));
	}

	ResultActions refresh(String refreshToken) throws Exception {
		return postJson("/api/v1/auth/refresh", "{\"refreshToken\":\"%s\"}".formatted(refreshToken));
	}

	ResultActions logout(String refreshToken) throws Exception {
		return postJson("/api/v1/auth/logout", "{\"refreshToken\":\"%s\"}".formatted(refreshToken));
	}

	ResultActions logoutAll(String accessToken) throws Exception {
		return mvc.perform(post("/api/v1/auth/logout-all").header("Authorization", "Bearer " + accessToken));
	}

	ResultActions forgot(String email) throws Exception {
		return postJson("/api/v1/auth/password/forgot", "{\"email\":\"%s\"}".formatted(email));
	}

	ResultActions reset(String token, String newPassword) throws Exception {
		return postJson("/api/v1/auth/password/reset",
				"{\"token\":\"%s\",\"newPassword\":\"%s\"}".formatted(token, newPassword));
	}

	Tokens loginOk(String email, String password) throws Exception {
		return Tokens.from(login(email, password).andReturn().getResponse().getContentAsString());
	}

	private ResultActions postJson(String path, String body) throws Exception {
		return mvc.perform(post(path).contentType(MediaType.APPLICATION_JSON).content(body));
	}

	record Tokens(String access, String refresh) {

		static Tokens from(String json) {
			return new Tokens(JsonPath.read(json, "$.accessToken"), JsonPath.read(json, "$.refreshToken"));
		}
	}

}
