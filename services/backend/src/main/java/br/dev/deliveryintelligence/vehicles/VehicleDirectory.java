package br.dev.deliveryintelligence.vehicles;

import java.util.UUID;

/** API pública do módulo: outros módulos verificam posse de veículo sem acessar internos. */
public interface VehicleDirectory {

	/** O veículo existe, está ativo e pertence ao usuário. */
	boolean isActiveVehicleOf(UUID userId, UUID vehicleId);

}
