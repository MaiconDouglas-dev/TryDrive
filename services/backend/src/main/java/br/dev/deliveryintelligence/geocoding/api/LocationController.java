package br.dev.deliveryintelligence.geocoding.api;

import java.math.BigDecimal;
import java.util.List;
import java.util.UUID;

import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RestController;

import br.dev.deliveryintelligence.addresses.ImportGeocoding.LineLocation;
import br.dev.deliveryintelligence.geocoding.application.LocationService;
import br.dev.deliveryintelligence.platform.CurrentUser;
import br.dev.deliveryintelligence.platform.InvalidInputException;

/**
 * Localização de uma linha importada: escolher um candidato OU colocar um pino (com entrada opcional). Validado contra
 * a cobertura da base e o acesso viário; 422 {@code OUTSIDE_COVERAGE}/{@code LOCATION_NOT_ROUTABLE}, 503
 * {@code ROUTING_UNAVAILABLE}. {@code remember} grava na memória privada do usuário.
 */
@RestController
class LocationController {

	private final LocationService service;

	LocationController(LocationService service) {
		this.service = service;
	}

	record LocationRequest(Integer candidateRank, BigDecimal lat, BigDecimal lng, String entrance, Boolean remember,
			Long version) {

		@Override
		public String toString() {
			return "LocationRequest[***]";
		}
	}

	record LocationResponse(LineLocation location, List<String> warnings) {
	}

	@PutMapping("/api/v1/imports/{id}/lines/{lineNo}/location")
	LocationResponse locate(CurrentUser user, @PathVariable UUID id, @PathVariable int lineNo,
			@RequestBody LocationRequest request) {
		boolean byCandidate = request.candidateRank() != null;
		boolean byPin = request.lat() != null || request.lng() != null;
		InvalidInputException.check(byCandidate != byPin, "candidateRank",
				"Informe candidateRank OU lat/lng (pino manual).");
		boolean remember = Boolean.TRUE.equals(request.remember());
		LocationService.Result r;
		if (byCandidate) {
			InvalidInputException.check(request.entrance() == null, "entrance", "Só com pino manual.");
			r = service.selectCandidate(user.id(), id, lineNo, request.candidateRank(), remember, request.version());
		}
		else {
			InvalidInputException.check(request.lat() != null && request.lng() != null, "lat", "Informe lat e lng.");
			r = service.pin(user.id(), id, lineNo, request.lat().doubleValue(), request.lng().doubleValue(),
					request.entrance(), remember, request.version());
		}
		return new LocationResponse(r.location(), r.warnings());
	}

}
