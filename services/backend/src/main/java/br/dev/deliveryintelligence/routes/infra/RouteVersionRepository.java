package br.dev.deliveryintelligence.routes.infra;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

import org.springframework.data.repository.Repository;

import br.dev.deliveryintelligence.routes.domain.RouteVersion;

/** Acesso sempre a partir de uma rota já verificada como do usuário. */
public interface RouteVersionRepository extends Repository<RouteVersion, UUID> {

	Optional<RouteVersion> findByIdAndRouteId(UUID id, UUID routeId);

	List<RouteVersion> findAllByRouteIdOrderByNumberDesc(UUID routeId);

	RouteVersion save(RouteVersion version);

}
