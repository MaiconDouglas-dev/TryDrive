package br.dev.deliveryintelligence.vehicles.application;

import java.time.Clock;
import java.time.Instant;
import java.util.List;
import java.util.UUID;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import br.dev.deliveryintelligence.platform.ConflictException;
import br.dev.deliveryintelligence.platform.NotFoundException;
import br.dev.deliveryintelligence.platform.Uuid7;
import br.dev.deliveryintelligence.vehicles.domain.Vehicle;
import br.dev.deliveryintelligence.vehicles.infra.VehicleProperties;
import br.dev.deliveryintelligence.vehicles.infra.VehicleRepository;

/** Todas as operações recebem o dono; veículo de outro usuário é indistinguível de inexistente (404). */
@Service
public class VehicleService {

	public static final String VEHICLE_LIMIT_REACHED = "VEHICLE_LIMIT_REACHED";

	private final VehicleRepository vehicles;

	private final VehicleProperties properties;

	private final Clock clock;

	VehicleService(VehicleRepository vehicles, VehicleProperties properties, Clock clock) {
		this.vehicles = vehicles;
		this.properties = properties;
		this.clock = clock;
	}

	@Transactional(readOnly = true)
	public List<Vehicle> list(UUID userId) {
		return vehicles.findAllByUserIdAndArchivedAtIsNullOrderByCreatedAtAscIdAsc(userId);
	}

	@Transactional(readOnly = true)
	public Vehicle get(UUID userId, UUID vehicleId) {
		return owned(userId, vehicleId);
	}

	@Transactional
	public Vehicle create(UUID userId, Vehicle.VehicleData data) {
		if (vehicles.countByUserIdAndArchivedAtIsNull(userId) >= properties.maxPerUser()) {
			throw new ConflictException(VEHICLE_LIMIT_REACHED);
		}
		Instant now = clock.instant();
		return vehicles.saveAndFlush(Vehicle.create(Uuid7.next(now), userId, data, now));
	}

	@Transactional
	public Vehicle replace(UUID userId, UUID vehicleId, Vehicle.VehicleData data, Long expectedVersion) {
		Vehicle vehicle = owned(userId, vehicleId);
		ConflictException.requireVersion(expectedVersion, vehicle.getVersion());
		vehicle.replace(data, clock.instant());
		return vehicles.saveAndFlush(vehicle);
	}

	/** Arquiva em vez de apagar: rotas futuras guardam o veículo usado para o histórico de custos. */
	@Transactional
	public void archive(UUID userId, UUID vehicleId) {
		owned(userId, vehicleId).archive(clock.instant());
	}

	private Vehicle owned(UUID userId, UUID vehicleId) {
		return vehicles.findByIdAndUserIdAndArchivedAtIsNull(vehicleId, userId)
			.orElseThrow(() -> new NotFoundException("Vehicle"));
	}

}
