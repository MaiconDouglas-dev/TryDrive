package br.dev.deliveryintelligence;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

import java.util.UUID;

import com.jayway.jsonpath.JsonPath;

import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;

/** Confirma um lote como o app: com a versão que acabou de ler e uma chave por tentativa (ADR-0011). */
public final class TestCommits {

	private TestCommits() {
	}

	public static ResultActions commit(MockMvc mvc, String accessToken, String route, String batch) throws Exception {
		return commit(mvc, accessToken, route, batch, "REJECT");
	}

	public static ResultActions commit(MockMvc mvc, String accessToken, String route, String batch, String onDuplicate)
			throws Exception {
		return commit(mvc, accessToken, route, batch, onDuplicate, currentVersion(mvc, accessToken, batch), newKey());
	}

	public static ResultActions commit(MockMvc mvc, String accessToken, String route, String batch, String onDuplicate,
			long version, String key) throws Exception {
		return mvc.perform(post("/api/v1/routes/{route}/imports/{batch}/commit", route, batch)
			.param("onDuplicateParcel", onDuplicate)
			.param("version", String.valueOf(version))
			.header("Idempotency-Key", key)
			.header("Authorization", TestUsers.bearer(accessToken)));
	}

	public static String newKey() {
		return "commit-" + UUID.randomUUID();
	}

	/** Lote que a conta não enxerga: 0, para o servidor é que recusar. */
	private static long currentVersion(MockMvc mvc, String accessToken, String batch) throws Exception {
		var response = mvc
			.perform(get("/api/v1/imports/{id}", batch).header("Authorization", TestUsers.bearer(accessToken)))
			.andReturn().getResponse();
		return response.getStatus() == 200
				? ((Number) JsonPath.read(response.getContentAsString(), "$.version")).longValue() : 0;
	}

}
