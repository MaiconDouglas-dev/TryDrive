package br.dev.deliveryintelligence.routes.planning;

import io.swagger.v3.oas.annotations.media.Schema;
import io.swagger.v3.oas.annotations.headers.Header;
import io.swagger.v3.oas.annotations.responses.ApiResponse;
import java.net.URI;
import java.util.UUID;

import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import br.dev.deliveryintelligence.platform.CurrentUser;
import br.dev.deliveryintelligence.routes.application.RouteViews.RouteDetails;
import br.dev.deliveryintelligence.routes.planning.OptimizationModel.RunView;

/**
 * Otimização assíncrona (CTO REVIEW 005, Missão 5). {@code POST} devolve 202 + {@code Location}; o cliente consulta até
 * {@code SUCCEEDED | FAILED | CANCELLED | STALE}; {@code apply} cria a versão nova (nunca automático).
 */
@RestController
@RequestMapping("/api/v1/routes/{routeId}/optimizations")
class OptimizationController {

	private final OptimizationService service;

	private final OptimizationApplyService applyService;

	OptimizationController(OptimizationService service, OptimizationApplyService applyService) {
		this.service = service;
		this.applyService = applyService;
	}

	@ApiResponse(responseCode = "202", description = "Otimização aceita (QUEUED); acompanhe pelo Location.", headers = {
			@Header(name = "Location", description = "URL da otimização.", schema = @Schema(type = "string", format = "uri")),
			@Header(name = "Retry-After", description = "Segundos sugeridos até consultar o status.", schema = @Schema(type = "integer")) })
	@PostMapping
	ResponseEntity<RunView> create(CurrentUser user, @PathVariable UUID routeId,
			@RequestBody(required = false) OptimizationService.Request request,
			@RequestHeader(name = "Idempotency-Key", required = false) String idempotencyKey) {
		var body = request == null ? new OptimizationService.Request(null, null, null, null, null) : request;
		var accepted = service.request(user.id(), routeId, body, idempotencyKey);
		URI location = URI.create("/api/v1/routes/" + routeId + "/optimizations/" + accepted.run().id());
		return ResponseEntity.accepted().location(location).header("Retry-After", "2").body(accepted.run());
	}

	@GetMapping("/{optimizationId}")
	RunView get(CurrentUser user, @PathVariable UUID routeId, @PathVariable UUID optimizationId) {
		return service.get(user.id(), routeId, optimizationId);
	}

	@DeleteMapping("/{optimizationId}")
	RunView cancel(CurrentUser user, @PathVariable UUID routeId, @PathVariable UUID optimizationId) {
		return service.cancel(user.id(), routeId, optimizationId);
	}

	@PostMapping("/{optimizationId}/apply")
	RouteDetails apply(CurrentUser user, @PathVariable UUID routeId, @PathVariable UUID optimizationId) {
		return applyService.apply(user.id(), routeId, optimizationId);
	}

}
