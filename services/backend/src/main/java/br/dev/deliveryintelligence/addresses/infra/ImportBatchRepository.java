package br.dev.deliveryintelligence.addresses.infra;

import java.util.Optional;
import java.util.UUID;

import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.data.repository.Repository;

import br.dev.deliveryintelligence.addresses.domain.ImportBatch;

/** Só buscas com o dono (anti-BOLA por construção, como em VehicleRepository). */
public interface ImportBatchRepository extends Repository<ImportBatch, UUID> {

	/** Linhas carregadas na mesma consulta: a resposta é montada fora da transação (open-in-view desligado). */
	@EntityGraph(attributePaths = "lines", type = EntityGraph.EntityGraphType.LOAD)
	Optional<ImportBatch> findByIdAndUserId(UUID id, UUID userId);

	ImportBatch saveAndFlush(ImportBatch batch);

	/** Uso interno do worker de geocodificação (sem dono: a linha veio da própria fila). */
	@EntityGraph(attributePaths = "lines", type = EntityGraph.EntityGraphType.LOAD)
	@Query("select b from ImportBatch b where b.id = (select l.batch.id from ImportLine l where l.id = :lineId)")
	Optional<ImportBatch> findByLineId(@Param("lineId") UUID lineId);

	long countByUserIdAndCommittedRouteIdIsNull(UUID userId);

	/** Linhas saem junto pela FK em cascata do banco. */
	@Modifying
	@Query("delete from ImportBatch b where b.committedRouteId is null and b.createdAt < :cutoff")
	int deleteUncommittedCreatedBefore(@Param("cutoff") java.time.Instant cutoff);

	@Modifying
	@Query("delete from ImportBatch b where b.committedRouteId is not null and b.committedAt < :cutoff")
	int deleteCommittedBefore(@Param("cutoff") java.time.Instant cutoff);

}
