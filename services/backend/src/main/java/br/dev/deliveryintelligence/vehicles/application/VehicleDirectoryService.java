package br.dev.deliveryintelligence.vehicles.application;

import java.util.UUID;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import br.dev.deliveryintelligence.vehicles.VehicleDirectory;
import br.dev.deliveryintelligence.vehicles.infra.VehicleRepository;

@Service
class VehicleDirectoryService implements VehicleDirectory {

	private final VehicleRepository vehicles;

	VehicleDirectoryService(VehicleRepository vehicles) {
		this.vehicles = vehicles;
	}

	@Override
	@Transactional(readOnly = true)
	public boolean isActiveVehicleOf(UUID userId, UUID vehicleId) {
		return vehicleId != null && vehicles.findByIdAndUserIdAndArchivedAtIsNull(vehicleId, userId).isPresent();
	}

}
