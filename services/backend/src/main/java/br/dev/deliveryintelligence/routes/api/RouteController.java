package br.dev.deliveryintelligence.routes.api;

import io.swagger.v3.oas.annotations.Parameter;
import io.swagger.v3.oas.annotations.media.Schema;
import io.swagger.v3.oas.annotations.headers.Header;
import io.swagger.v3.oas.annotations.responses.ApiResponse;
import java.math.BigDecimal;
import java.net.URI;
import java.time.LocalDate;
import java.time.LocalTime;
import java.util.List;
import java.util.UUID;

import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import br.dev.deliveryintelligence.platform.CurrentUser;
import br.dev.deliveryintelligence.routes.application.RouteService;
import br.dev.deliveryintelligence.routes.application.RouteViews.CommitResult;
import br.dev.deliveryintelligence.routes.application.RouteViews.RouteDetails;
import br.dev.deliveryintelligence.routes.application.RouteViews.RouteSummary;
import br.dev.deliveryintelligence.routes.application.RouteViews.VersionView;
import br.dev.deliveryintelligence.routes.domain.EndMode;
import br.dev.deliveryintelligence.routes.domain.GeoPoint;
import br.dev.deliveryintelligence.routes.domain.Route;
import br.dev.deliveryintelligence.routes.domain.StopPriority;

@RestController
@RequestMapping("/api/v1/routes")
class RouteController {

	private final RouteService service;

	RouteController(RouteService service) {
		this.service = service;
	}

	@ApiResponse(responseCode = "201", description = "Rota criado.", headers = @Header(name = "Location", description = "URL do recurso criado.", schema = @Schema(type = "string", format = "uri")))
	@PostMapping
	ResponseEntity<RouteDetails> create(CurrentUser user, @RequestBody RouteRequest request,
			@RequestHeader(name = "Idempotency-Key", required = false) String idempotencyKey) {
		RouteDetails route = service.create(user.id(), request.toPlan(), idempotencyKey);
		return ResponseEntity.created(URI.create("/api/v1/routes/" + route.id())).body(route);
	}

	@GetMapping
	List<RouteSummary> list(CurrentUser user,
			@RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
			@RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to) {
		return service.list(user.id(), from, to);
	}

	@GetMapping("/{id}")
	RouteDetails get(CurrentUser user, @PathVariable UUID id) {
		return service.get(user.id(), id);
	}

	@PutMapping("/{id}")
	RouteDetails replace(CurrentUser user, @PathVariable UUID id, @RequestBody RouteRequest request) {
		return service.replacePlan(user.id(), id, request.toPlan(), request.version());
	}

	@DeleteMapping("/{id}")
	@ResponseStatus(HttpStatus.NO_CONTENT)
	void archive(CurrentUser user, @PathVariable UUID id) {
		service.archive(user.id(), id);
	}

	/**
	 * Liga o lote revisado à rota (ADR-0011). {@code version}: a versão do lote que a pessoa revisou; se ele mudou, 409
	 * {@code VERSION_CONFLICT}. {@code Idempotency-Key}: identifica a tentativa. Sem resposta, use
	 * {@code POST /imports/{id}/commit-recovery} com os mesmos dados; não repita com outra versão.
	 */
	@PostMapping("/{id}/imports/{batchId}/commit")
	CommitResult commitImport(CurrentUser user, @PathVariable UUID id, @PathVariable UUID batchId,
			@RequestParam(defaultValue = "REJECT") Route.DuplicateParcelPolicy onDuplicateParcel,
			@Parameter(required = true) @RequestParam(required = false) Long version,
			@Parameter(required = true) @RequestHeader(name = "Idempotency-Key", required = false) String idempotencyKey) {
		return service.commitImport(user.id(), id, batchId, onDuplicateParcel, version, idempotencyKey);
	}

	@PutMapping("/{id}/sequence")
	RouteDetails reorder(CurrentUser user, @PathVariable UUID id, @RequestBody SequenceRequest request) {
		return service.reorder(user.id(), id, request.stopIds(), request.version());
	}

	@PutMapping("/{id}/stops/{stopId}")
	RouteDetails planStop(CurrentUser user, @PathVariable UUID id, @PathVariable UUID stopId,
			@RequestBody StopPlanRequest r) {
		return service.planStop(user.id(), id, stopId, r.priority() == null ? StopPriority.NORMAL : r.priority(),
				Boolean.TRUE.equals(r.locked()), r.windowStart(), r.windowEnd(), r.serviceTimeS(), r.notes(), r.version());
	}

	@GetMapping("/{id}/versions")
	List<VersionView> versions(CurrentUser user, @PathVariable UUID id) {
		return service.versions(user.id(), id);
	}

	record Point(BigDecimal lat, BigDecimal lng, String label) {
	}

	record RouteRequest(LocalDate serviceDate, String name, UUID vehicleId, Point start, EndMode endMode, Point end,
			Long version) {

		Route.Plan toPlan() {
			return new Route.Plan(serviceDate, name, vehicleId,
					start == null ? null : GeoPoint.of(start.lat(), start.lng(), start.label(), "start"),
					endMode == null ? EndMode.RETURN_TO_START : endMode,
					end == null ? null : GeoPoint.of(end.lat(), end.lng(), end.label(), "end"));
		}
	}

	record SequenceRequest(List<UUID> stopIds, Long version) {
	}

	record StopPlanRequest(StopPriority priority, Boolean locked, LocalTime windowStart, LocalTime windowEnd,
			Integer serviceTimeS, String notes, Long version) {
	}

}
