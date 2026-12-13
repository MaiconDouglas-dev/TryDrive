package br.dev.deliveryintelligence.vehicles.infra;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

import org.springframework.data.repository.Repository;

import br.dev.deliveryintelligence.vehicles.domain.Vehicle;

/**
 * Sem {@code findById}: toda busca exige o dono, para que esquecer o filtro por usuário não compile (anti-BOLA).
 */
public interface VehicleRepository extends Repository<Vehicle, UUID> {

	Optional<Vehicle> findByIdAndUserIdAndArchivedAtIsNull(UUID id, UUID userId);

	List<Vehicle> findAllByUserIdAndArchivedAtIsNullOrderByCreatedAtAscIdAsc(UUID userId);

	long countByUserIdAndArchivedAtIsNull(UUID userId);

	Vehicle saveAndFlush(Vehicle vehicle);

}
