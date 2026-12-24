package br.dev.deliveryintelligence.platform.web;

import java.util.List;
import java.util.Map;
import java.util.Set;

import org.springdoc.core.customizers.GlobalOpenApiCustomizer;
import org.springdoc.core.customizers.OperationCustomizer;
import org.springdoc.core.utils.SpringDocUtils;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

import br.dev.deliveryintelligence.platform.CurrentSession;
import br.dev.deliveryintelligence.platform.CurrentUser;
import io.swagger.v3.oas.models.Components;
import io.swagger.v3.oas.models.OpenAPI;
import io.swagger.v3.oas.models.Operation;
import io.swagger.v3.oas.models.PathItem;
import io.swagger.v3.oas.models.headers.Header;
import io.swagger.v3.oas.models.info.Info;
import io.swagger.v3.oas.models.media.ArraySchema;
import io.swagger.v3.oas.models.media.Content;
import io.swagger.v3.oas.models.media.IntegerSchema;
import io.swagger.v3.oas.models.media.MediaType;
import io.swagger.v3.oas.models.media.ObjectSchema;
import io.swagger.v3.oas.models.media.Schema;
import io.swagger.v3.oas.models.media.StringSchema;
import io.swagger.v3.oas.models.responses.ApiResponse;
import io.swagger.v3.oas.models.responses.ApiResponses;
import io.swagger.v3.oas.models.security.SecurityRequirement;
import io.swagger.v3.oas.models.security.SecurityScheme;

/**
 * Contrato OpenAPI gerado do código (docs/api/openapi.json, consumido pelo cliente Dart). Aqui fica só o que o
 * springdoc não deduz sozinho: o {@link CurrentUser} vem do token (não é parâmetro), o esquema Bearer JWT, quais
 * operações são públicas e o formato de erro RFC 9457. Status 201/202/204 de quem devolve {@code ResponseEntity}
 * ficam anotados no próprio controller ({@code @ApiResponse}); o OpenApiExportIT cobra isso.
 */
@Configuration
class OpenApiConfiguration {

	static final String BEARER = "bearerAuth";

	static final String PROBLEM = "Problem";

	/** Operações sem token: espelha SecurityConfiguration (POST de cadastro, login, refresh e logout). */
	static final Set<String> PUBLIC_OPERATIONS = Set.of("POST /api/v1/auth/register", "POST /api/v1/auth/login",
			"POST /api/v1/auth/refresh", "POST /api/v1/auth/logout", "POST /api/v1/auth/password/forgot",
			"POST /api/v1/auth/password/reset", "POST /api/v1/auth/federated/nonce",
			"POST /api/v1/auth/federated/google", "POST /api/v1/auth/federated/apple");

	static {
		// Resolvido por CurrentUserArgumentResolver a partir do JWT: nunca é enviado pelo cliente.
		SpringDocUtils.getConfig().addRequestWrapperToIgnore(CurrentUser.class, CurrentSession.class);
	}

	@Bean
	OpenAPI deliveryIntelligenceOpenApi() {
		return new OpenAPI()
			.info(new Info().title("Delivery Intelligence API").version("v1")
				.description("API do backend (nome interno provisório). Erros em RFC 9457 (application/problem+json) "
						+ "com campo code estável. Durações do OSRM são estimativas sem trânsito em tempo real."))
			.components(new Components()
				.addSecuritySchemes(BEARER, new SecurityScheme().type(SecurityScheme.Type.HTTP).scheme("bearer")
					.bearerFormat("JWT").description("Access token de /api/v1/auth/login ou /api/v1/auth/refresh.")))
			.addSecurityItem(new SecurityRequirement().addList(BEARER));
	}

	/**
	 * Nome estável por operação e uma tag por controller: o gerador Dart cria uma classe por tag e um método por
	 * operationId (ex.: {@code OptimizationApi.optimizationCreate}), em vez de {@code get_1}, {@code get_2}.
	 */
	@Bean
	OperationCustomizer stableOperationNames() {
		return (operation, handler) -> {
			String feature = handler.getBeanType().getSimpleName().replace("Controller", "");
			String prefix = Character.toLowerCase(feature.charAt(0)) + feature.substring(1);
			String name = handler.getMethod().getName();
			operation.setOperationId(prefix + Character.toUpperCase(name.charAt(0)) + name.substring(1));
			// "Import" é palavra reservada em Dart/Java: o gerador viraria "import2".
			operation.setTags(List.of(feature.equals("Import") ? "AddressImport" : feature));
			return operation;
		};
	}

	@Bean
	GlobalOpenApiCustomizer securityAndErrorsCustomizer() {
		return openApi -> {
			// Aqui, e não no bean OpenAPI: o springdoc descarta componentes declarados lá antes de referenciá-los.
			openApi.getComponents().addSchemas(PROBLEM, problemSchema()).addHeaders("Retry-After",
					new Header().description("Segundos até tentar de novo.").schema(new IntegerSchema()));
			openApi.getPaths().forEach((path, item) -> item.readOperationsMap()
				.forEach((method, operation) -> customize(method + " " + path, operation)));
			openApi.getComponents().getSchemas().values().forEach(OpenApiConfiguration::allowNullWhenOptional);
		};
	}

	private static void customize(String key, Operation operation) {
		ApiResponses responses = operation.getResponses();
		if (operation.getParameters() != null) {
			operation.getParameters().stream().filter(p -> "Idempotency-Key".equals(p.getName()))
				.forEach(p -> p.description(Boolean.TRUE.equals(p.getRequired())
						? "Obrigatória: identifica a tentativa de confirmar o lote. Repetir a confirmação já gravada "
								+ "devolve 409 IMPORT_ALREADY_COMMITTED; com outros dados, 409 IDEMPOTENCY_KEY_REUSED."
						: "Opcional. Repetir a mesma chave com o mesmo corpo devolve o resultado "
								+ "original; com corpo diferente, 409 IDEMPOTENCY_KEY_REUSED."));
		}
		if (PUBLIC_OPERATIONS.contains(key)) {
			operation.setSecurity(List.of()); // sobrescreve o requisito global
		}
		else {
			responses.putIfAbsent("401", problem("Token ausente, inválido ou expirado. Renove com /auth/refresh."));
		}
		responses.putIfAbsent("400", problem("Entrada inválida (code, field)."));
		if (key.contains("{")) {
			responses.putIfAbsent("404", problem("Recurso inexistente ou de outro usuário."));
		}
		if (!key.startsWith(PathItem.HttpMethod.GET.name())) {
			responses.putIfAbsent("409", problem("Conflito de estado ou revisão (code descreve o motivo)."));
		}
		for (String status : EXTRA_ERRORS.getOrDefault(key, List.of())) {
			responses.putIfAbsent(status, switch (status) {
				case "401" -> problem("Credenciais ou token recusados (code: INVALID_CREDENTIALS, "
						+ "INVALID_REFRESH_TOKEN ou FEDERATED_TOKEN_INVALID).");
				case "403" -> problem("ENTITLEMENT_EXCEEDED: o plano não permite (entitlement, limit).");
				case "422" -> problem("OUTSIDE_COVERAGE ou LOCATION_NOT_ROUTABLE.");
				case "429" -> withRetryAfter(problem("Limite de uso excedido; respeite Retry-After."));
				case "503" -> withRetryAfter(problem("Dependência indisponível ou fila cheia; respeite Retry-After."));
				default -> throw new IllegalStateException(status);
			});
		}
	}

	/** Erros que só algumas operações produzem (conferidos nos serviços: Entitlement, 422, rate limit, 503). */
	static final Map<String, List<String>> EXTRA_ERRORS = Map.ofEntries(
			Map.entry("POST /api/v1/imports/{id}/commit-recovery", List.of("503")),
			Map.entry("POST /api/v1/auth/register", List.of("429")),
			Map.entry("POST /api/v1/auth/login", List.of("401", "429")),
			Map.entry("POST /api/v1/auth/refresh", List.of("401", "429")),
			Map.entry("POST /api/v1/auth/logout", List.of("429")),
			Map.entry("POST /api/v1/auth/logout-all", List.of("429")),
			Map.entry("POST /api/v1/auth/password/forgot", List.of("429", "503")),
			Map.entry("POST /api/v1/auth/password/reset", List.of("429")),
			Map.entry("POST /api/v1/auth/federated/nonce", List.of("429")),
			Map.entry("POST /api/v1/auth/federated/google", List.of("401", "429", "503")),
			Map.entry("POST /api/v1/auth/federated/apple", List.of("401", "429", "503")),
			Map.entry("POST /api/v1/routes/{id}/imports/{batchId}/commit", List.of("403")),
			Map.entry("PUT /api/v1/imports/{id}/lines/{lineNo}/location", List.of("422", "503")),
			Map.entry("POST /api/v1/routes/{routeId}/optimizations", List.of("429", "503")));

	private static ApiResponse withRetryAfter(ApiResponse response) {
		return response.addHeaderObject("Retry-After", new Header().$ref("#/components/headers/Retry-After"));
	}

	/**
	 * O Jackson do backend serializa {@code null} explicitamente ({@code "displayName": null}). Propriedade que não é
	 * obrigatória é, então, "opcional e anulável" (OpenAPI 3.1: {@code type: [X, "null"]}); sem isso o cliente
	 * gerado falha ao ler a resposta real (achado no ciclo 3.1.1 com o backend local).
	 */
	@SuppressWarnings({ "rawtypes", "unchecked" })
	static void allowNullWhenOptional(Schema schema) {
		if (schema.getProperties() == null) {
			return;
		}
		Set<String> required = schema.getRequired() == null ? Set.of() : Set.copyOf(schema.getRequired());
		Map<String, Schema> properties = schema.getProperties();
		properties.replaceAll((name, property) -> required.contains(name) ? property : nullable(property));
	}

	@SuppressWarnings({ "rawtypes", "unchecked" })
	private static Schema nullable(Schema property) {
		if (property.get$ref() != null) {
			Schema reference = new Schema();
			reference.set$ref(property.get$ref());
			Schema none = new Schema();
			none.addType("null");
			Schema either = new Schema();
			either.setAnyOf(java.util.Arrays.asList(reference, none));
			return either;
		}
		if (property.getTypes() == null || property.getTypes().isEmpty()) {
			if (property.getType() == null) {
				return property; // sem tipo declarado (ex.: anyOf): já aceita qualquer valor
			}
			property.addType(property.getType());
		}
		property.addType("null");
		return property;
	}

	static ApiResponse problem(String description) {
		return new ApiResponse().description(description)
			.content(new Content().addMediaType("application/problem+json",
					new MediaType().schema(new Schema<>().$ref("#/components/schemas/" + PROBLEM))));
	}

	@SuppressWarnings("rawtypes")
	private static Schema problemSchema() {
		Map<String, Schema> properties = new java.util.LinkedHashMap<>();
		properties.put("type", new StringSchema().format("uri"));
		properties.put("title", new StringSchema());
		properties.put("status", new IntegerSchema());
		properties.put("detail", new StringSchema());
		properties.put("instance", new StringSchema().format("uri"));
		properties.put("code", new StringSchema().description("Código estável para o cliente decidir o que fazer."));
		properties.put("field", new StringSchema().description("Campo inválido, quando houver."));
		properties.put("errors", new ArraySchema().items(new ObjectSchema()).description("Erros por campo."));
		return new ObjectSchema().properties(properties).required(List.of("status", "code"))
			.description("RFC 9457 Problem Details; pode trazer outras propriedades conforme o code.");
	}

}
