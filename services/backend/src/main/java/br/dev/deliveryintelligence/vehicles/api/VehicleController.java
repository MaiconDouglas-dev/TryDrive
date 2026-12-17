package br.dev.deliveryintelligence.vehicles.api;

import io.swagger.v3.oas.annotations.media.Schema;
import io.swagger.v3.oas.annotations.headers.Header;
import io.swagger.v3.oas.annotations.responses.ApiResponse;
import java.math.BigDecimal;
import java.net.URI;
import java.time.Instant;
import java.util.List;
import java.util.UUID;

import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import br.dev.deliveryintelligence.platform.CurrentUser;
import br.dev.deliveryintelligence.vehicles.application.VehicleService;
import br.dev.deliveryintelligence.vehicles.domain.CostPerKm;
import br.dev.deliveryintelligence.vehicles.domain.FuelType;
import br.dev.deliveryintelligence.vehicles.domain.Vehicle;
import br.dev.deliveryintelligence.vehicles.domain.VehicleType;

@RestController
@RequestMapping("/api/v1/vehicles")
class VehicleController {

	/** Enquanto não houver dados de roteamento específicos para moto, todo veículo usa o perfil de carro (PRD RF-03). */
	static final String ROUTING_PROFILE = "car";

	private final VehicleService service;

	VehicleController(VehicleService service) {
		this.service = service;
	}

	@GetMapping
	List<VehicleResponse> list(CurrentUser user) {
		return service.list(user.id()).stream().map(VehicleResponse::from).toList();
	}

	@GetMapping("/{id}")
	VehicleResponse get(CurrentUser user, @PathVariable UUID id) {
		return VehicleResponse.from(service.get(user.id(), id));
	}

	@ApiResponse(responseCode = "201", description = "Veículo criado.", headers = @Header(name = "Location", description = "URL do recurso criado.", schema = @Schema(type = "string", format = "uri")))
	@PostMapping
	ResponseEntity<VehicleResponse> create(CurrentUser user, @RequestBody VehicleRequest request) {
		Vehicle vehicle = service.create(user.id(), request.toData());
		return ResponseEntity.created(URI.create("/api/v1/vehicles/" + vehicle.getId())).body(VehicleResponse.from(vehicle));
	}

	@PutMapping("/{id}")
	VehicleResponse replace(CurrentUser user, @PathVariable UUID id, @RequestBody VehicleRequest request) {
		return VehicleResponse.from(service.replace(user.id(), id, request.toData(), request.version()));
	}

	@DeleteMapping("/{id}")
	@ResponseStatus(HttpStatus.NO_CONTENT)
	void archive(CurrentUser user, @PathVariable UUID id) {
		service.archive(user.id(), id);
	}

	record VehicleRequest(VehicleType type, String name, FuelType fuelType, BigDecimal consumptionKmPerUnit,
			Integer fuelPriceCents, BigDecimal costPerKmOverrideCents, Integer capacityVolumeL,
			Integer capacityWeightKg, Long version) {

		Vehicle.VehicleData toData() {
			return new Vehicle.VehicleData(type, name, fuelType, consumptionKmPerUnit, fuelPriceCents,
					costPerKmOverrideCents, capacityVolumeL, capacityWeightKg);
		}
	}

	record VehicleResponse(UUID id, VehicleType type, String name, FuelType fuelType, FuelType.EnergyUnit energyUnit,
			BigDecimal consumptionKmPerUnit, Integer fuelPriceCents, BigDecimal costPerKmOverrideCents,
			CostPerKm costPerKm, Integer capacityVolumeL, Integer capacityWeightKg, String routingProfile,
			List<String> warnings, Instant createdAt, Long version) {

		static VehicleResponse from(Vehicle v) {
			return new VehicleResponse(v.getId(), v.getType(), v.getName(), v.getFuelType(), v.getFuelType().unit(),
					v.getConsumptionKmPerUnit(), v.getFuelPriceCents(), v.getCostPerKmOverrideCents(), v.costPerKm(),
					v.getCapacityVolumeL(), v.getCapacityWeightKg(), ROUTING_PROFILE, v.warnings(), v.getCreatedAt(),
					v.getVersion());
		}
	}

}
