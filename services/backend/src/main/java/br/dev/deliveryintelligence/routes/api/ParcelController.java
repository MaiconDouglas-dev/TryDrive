package br.dev.deliveryintelligence.routes.api;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.UUID;

import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import br.dev.deliveryintelligence.platform.CurrentUser;
import br.dev.deliveryintelligence.routes.application.ParcelService;
import br.dev.deliveryintelligence.routes.domain.FailureReason;
import br.dev.deliveryintelligence.routes.domain.GeoPoint;
import br.dev.deliveryintelligence.routes.domain.ParcelStatus;

@RestController
@RequestMapping("/api/v1/parcels")
class ParcelController {

	private final ParcelService service;

	ParcelController(ParcelService service) {
		this.service = service;
	}

	/** Uma ação da execução. Reenviar com o mesmo {@code Idempotency-Key} devolve o resultado original. */
	@PostMapping("/{id}/transitions")
	ParcelService.TransitionResult transition(CurrentUser user, @PathVariable UUID id,
			@RequestHeader(name = "Idempotency-Key", required = false) String idempotencyKey,
			@RequestBody TransitionRequest request) {
		GeoPoint location = request.location() == null ? null
				: GeoPoint.of(request.location().lat(), request.location().lng(), null, "location");
		return service.transition(user.id(), id, request.to(), request.reason(), request.deviceTime(), location,
				idempotencyKey);
	}

	record Location(BigDecimal lat, BigDecimal lng) {
	}

	record TransitionRequest(ParcelStatus to, FailureReason reason, Instant deviceTime, Location location) {
	}

}
