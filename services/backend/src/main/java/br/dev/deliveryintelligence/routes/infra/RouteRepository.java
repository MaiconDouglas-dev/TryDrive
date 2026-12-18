package br.dev.deliveryintelligence.routes.infra;

import java.time.LocalDate;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.Repository;

import br.dev.deliveryintelligence.routes.domain.Route;

/** Só buscas com o dono; rotas arquivadas são tratadas como inexistentes. */
public interface RouteRepository extends Repository<Route, UUID> {

	@EntityGraph(attributePaths = "stops")
	Optional<Route> findByIdAndUserIdAndArchivedAtIsNull(UUID id, UUID userId);

	/** Paradas no mesmo SELECT; as encomendas vêm em lotes (@BatchSize em Stop): sem N+1 no resumo com progresso. */
	@EntityGraph(attributePaths = "stops")
	List<Route> findAllByUserIdAndArchivedAtIsNullAndServiceDateBetweenOrderByServiceDateDescCreatedAtDesc(UUID userId,
			LocalDate from, LocalDate to);

	/** Rota criada com esta chave, arquivada ou não (a chave não volta a valer depois do arquivamento). */
	@EntityGraph(attributePaths = "stops")
	Optional<Route> findByUserIdAndIdempotencyKey(UUID userId, String idempotencyKey);

	Route saveAndFlush(Route route);

	/** Revisão atual no banco (mantida por triggers; a entidade carregada pode estar defasada). */
	@Query("select r.revision from Route r where r.id = :id")
	long revisionOf(UUID id);

}
