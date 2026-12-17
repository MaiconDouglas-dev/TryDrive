package br.dev.deliveryintelligence.platform.api;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;

import java.lang.reflect.Method;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.Set;
import java.util.TreeSet;
import java.util.function.BiConsumer;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.context.annotation.Import;
import org.springframework.http.ResponseEntity;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.servlet.mvc.method.annotation.RequestMappingHandlerMapping;

import br.dev.deliveryintelligence.TestcontainersConfiguration;
import br.dev.deliveryintelligence.platform.CurrentSession;
import br.dev.deliveryintelligence.platform.CurrentUser;
import io.swagger.v3.oas.annotations.responses.ApiResponse;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;

/**
 * A especificação OpenAPI (docs/api/openapi.json, base do cliente Dart) é gerada do código. Este teste cobra a
 * semântica, não só a presença de caminhos: usuário autenticado nunca vira parâmetro, status de sucesso igual ao do
 * controller, Bearer JWT declarado e público só onde a SecurityConfiguration libera. Com {@code -Dopenapi.export=true}
 * grava o arquivo versionado.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Import(TestcontainersConfiguration.class)
class OpenApiExportIT {

	private static final Set<String> PUBLIC = Set.of("POST /api/v1/auth/register", "POST /api/v1/auth/login",
			"POST /api/v1/auth/refresh", "POST /api/v1/auth/logout", "POST /api/v1/auth/password/forgot",
			"POST /api/v1/auth/password/reset", "POST /api/v1/auth/federated/nonce",
			"POST /api/v1/auth/federated/google", "POST /api/v1/auth/federated/apple");

	private static final Set<String> CREDENTIAL_CHECKS = Set.of("POST /api/v1/auth/login", "POST /api/v1/auth/refresh",
			"POST /api/v1/auth/federated/google", "POST /api/v1/auth/federated/apple");

	private static final JsonMapper JSON = JsonMapper.builder().build();

	@Autowired
	MockMvc mvc;

	@Autowired
	@Qualifier("requestMappingHandlerMapping")
	RequestMappingHandlerMapping mapping;

	JsonNode spec;

	@BeforeEach
	void load() throws Exception {
		spec = JSON.readTree(mvc.perform(get("/v3/api-docs")).andReturn().getResponse().getContentAsString());
	}

	@Test
	void specCoversPhaseTwoEndpoints() throws Exception {
		assertThat(spec.path("paths").propertyNames()).contains("/api/v1/routes/{routeId}/optimizations",
				"/api/v1/imports/{id}/lines/{lineNo}/location", "/api/v1/address-memory", "/api/v1/auth/refresh",
				"/api/v1/imports/{id}/geocoding/retry");
		if (Boolean.getBoolean("openapi.export")) {
			Files.writeString(Path.of("../../docs/api/openapi.json"),
					JSON.writerWithDefaultPrettyPrinter().writeValueAsString(spec) + "\n");
		}
	}

	@Test
	void authenticatedUserIsNeverAParameter() {
		List<String> leaks = new ArrayList<>();
		forEachOperation((key, op) -> op.path("parameters").forEach(p -> {
			String ref = p.path("schema").path("$ref").asString("");
			String name = p.path("name").asString("");
			if ("user".equals(name) || "session".equals(name) || ref.endsWith("/" + CurrentUser.class.getSimpleName())
					|| ref.endsWith("/" + CurrentSession.class.getSimpleName())) {
				leaks.add(key);
			}
		}));
		assertThat(leaks).isEmpty();
		assertThat(spec.path("components").path("schemas").has(CurrentUser.class.getSimpleName())).isFalse();
		assertThat(spec.path("components").path("schemas").has(CurrentSession.class.getSimpleName())).isFalse();
	}

	@Test
	void successStatusesMatchControllers() {
		assertThat(successCodes("POST", "/api/v1/routes/{routeId}/optimizations")).containsExactly("202");
		assertThat(successCodes("POST", "/api/v1/imports")).containsExactly("201");
		assertThat(successCodes("POST", "/api/v1/vehicles")).containsExactly("201");
		assertThat(successCodes("POST", "/api/v1/routes")).containsExactly("201");
		assertThat(successCodes("DELETE", "/api/v1/address-memory/{id}")).containsExactly("204");
		assertThat(successCodes("POST", "/api/v1/auth/register")).containsExactly("201");
		assertThat(op("POST", "/api/v1/routes/{routeId}/optimizations").path("responses").path("202").path("headers")
			.propertyNames()).contains("Location", "Retry-After");
		assertThat(op("POST", "/api/v1/imports").path("responses").path("201").path("headers").has("Location"))
			.isTrue();
	}

	/**
	 * Regra geral: quem devolve {@code ResponseEntity} escolhe o status em tempo de execução, que o springdoc não
	 * enxerga, então declara o status de sucesso com {@code @ApiResponse}; quem usa {@code @ResponseStatus} aparece com
	 * esse status.
	 */
	@Test
	void everyHandlerDocumentsItsRealSuccessStatus() {
		List<String> problems = new ArrayList<>();
		mapping.getHandlerMethods().forEach((info, handler) -> {
			if (!handler.getBeanType().getPackageName().startsWith("br.dev.deliveryintelligence")) {
				return;
			}
			Method method = handler.getMethod();
			ResponseStatus status = method.getAnnotation(ResponseStatus.class);
			ApiResponse declared = method.getAnnotation(ApiResponse.class);
			for (String path : info.getPatternValues()) {
				for (var verb : info.getMethodsCondition().getMethods()) {
					Set<String> documented = successCodes(verb.name(), path);
					if (status != null && !documented.equals(Set.of(String.valueOf(status.value().value())))) {
						problems.add(verb + " " + path + " @ResponseStatus " + status.value() + " vs " + documented);
					}
					if (ResponseEntity.class.isAssignableFrom(method.getReturnType())
							&& (declared == null || !documented.equals(Set.of(declared.responseCode())))) {
						problems.add(verb + " " + path + " devolve ResponseEntity sem @ApiResponse coerente: "
								+ documented);
					}
				}
			}
		});
		assertThat(problems).isEmpty();
	}

	@Test
	void bearerSchemeAndPublicOperationsAreDeclared() {
		JsonNode scheme = spec.path("components").path("securitySchemes").path("bearerAuth");
		assertThat(scheme.path("type").asString("")).isEqualTo("http");
		assertThat(scheme.path("scheme").asString("")).isEqualTo("bearer");
		assertThat(scheme.path("bearerFormat").asString("")).isEqualTo("JWT");
		assertThat(spec.path("security").path(0).has("bearerAuth")).isTrue();
		forEachOperation((key, op) -> {
			boolean overridesToPublic = op.has("security") && op.path("security").isEmpty();
			assertThat(overridesToPublic).as(key).isEqualTo(PUBLIC.contains(key));
			// Protegidas: 401 de token. Públicas: só as que recusam credenciais (login, refresh, login social).
			assertThat(op.path("responses").has("401")).as(key)
				.isEqualTo(!PUBLIC.contains(key) || CREDENTIAL_CHECKS.contains(key));
		});
	}

	@Test
	void errorsUseProblemDetailsAndHeadersAreDocumented() {
		forEachOperation((key, op) -> op.path("responses").properties().forEach(e -> {
			// geradores de cliente rejeitam cabeçalho sem tipo (o swagger_parser falhou assim no ciclo 3.1.1)
			e.getValue().path("headers").properties().forEach(h -> assertThat(
					h.getValue().has("schema") || h.getValue().has("$ref")).as(key + " header " + h.getKey()).isTrue());
			if (e.getKey().startsWith("4") || e.getKey().startsWith("5")) {
				assertThat(e.getValue().path("content").path("application/problem+json").path("schema").path("$ref")
					.asString("")).as(key + " " + e.getKey()).isEqualTo("#/components/schemas/Problem");
			}
		}));
		JsonNode create = op("POST", "/api/v1/routes/{routeId}/optimizations");
		assertThat(create.path("responses").path("503").path("headers").has("Retry-After")).isTrue();
		assertThat(create.path("responses").path("429").path("headers").has("Retry-After")).isTrue();
		assertThat(names(create)).contains("Idempotency-Key");
		assertThat(names(op("POST", "/api/v1/parcels/{id}/transitions"))).contains("Idempotency-Key");
		assertThat(spec.path("components").path("schemas").path("Problem").path("required").toString())
			.contains("code");
	}

	/** O backend serializa null explícito: propriedade não obrigatória precisa aceitar null no contrato. */
	@Test
	void optionalPropertiesAcceptNull() {
		List<String> problems = new ArrayList<>();
		spec.path("components").path("schemas").properties().forEach(schema -> {
			Set<String> required = new TreeSet<>();
			schema.getValue().path("required").forEach(r -> required.add(r.asString("")));
			schema.getValue().path("properties").properties().forEach(p -> {
				JsonNode prop = p.getValue();
				boolean typeless = !prop.has("type") && !prop.has("$ref") && !prop.has("anyOf");
				boolean allowsNull = prop.path("type").toString().contains("\"null\"")
						|| prop.path("anyOf").toString().contains("\"null\"") || typeless;
				if (!required.contains(p.getKey()) && !allowsNull) {
					problems.add(schema.getKey() + "." + p.getKey());
				}
			});
		});
		assertThat(problems).isEmpty();
		assertThat(spec.path("components").path("schemas").path("RegisterRequest").path("required").toString())
			.contains("email", "password"); // obrigatórios de entrada continuam obrigatórios
	}

	private List<String> names(JsonNode operation) {
		List<String> out = new ArrayList<>();
		operation.path("parameters").forEach(p -> out.add(p.path("name").asString("")));
		return out;
	}

	private JsonNode op(String verb, String path) {
		JsonNode node = spec.path("paths").path(path).path(verb.toLowerCase());
		assertThat(node.isMissingNode()).as(verb + " " + path).isFalse();
		return node;
	}

	private Set<String> successCodes(String verb, String path) {
		Set<String> codes = new TreeSet<>();
		op(verb, path).path("responses").propertyNames().stream().filter(c -> c.startsWith("2")).forEach(codes::add);
		return codes;
	}

	private void forEachOperation(BiConsumer<String, JsonNode> action) {
		spec.path("paths").properties().forEach(p -> p.getValue().properties()
			.forEach(o -> action.accept(o.getKey().toUpperCase() + " " + p.getKey(), o.getValue())));
	}

}
