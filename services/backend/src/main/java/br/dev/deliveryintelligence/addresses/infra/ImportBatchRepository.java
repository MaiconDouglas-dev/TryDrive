package br.dev.deliveryintelligence.addresses.infra;

import java.util.Optional;
import java.util.UUID;

import jakarta.persistence.LockModeType;

import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.Lock;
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

	/** Limite de espera por trava, só nesta transação ({@code is_local}); não afeta a conexão devolvida ao pool. */
	@Query(value = "select set_config('lock_timeout', :limit, true)", nativeQuery = true)
	String limitLockWait(@Param("limit") String limit);

	/**
	 * Trava a linha do lote (ADR-0011): espera a gravação em curso e lê o estado já efetivado. Sem as linhas: o
	 * {@code FOR UPDATE} é só do lote.
	 */
	@Lock(LockModeType.PESSIMISTIC_WRITE)
	@Query("select b from ImportBatch b where b.id = :id and b.userId = :userId")
	Optional<ImportBatch> lockByIdAndUserId(@Param("id") UUID id, @Param("userId") UUID userId);

	/**
	 * Avança a versão do lote ainda aberto e na versão {@code reviewed}: nenhuma confirmação dela vale mais. Direto no
	 * banco, para não depender de o JPA achar que algo mudou; o contexto é limpo para a próxima leitura vir de lá.
	 */
	@Modifying(clearAutomatically = true)
	@Query("""
			update ImportBatch b set b.version = b.version + 1, b.updatedAt = :now
			where b.id = :id and b.userId = :userId and b.committedRouteId is null and b.version = :reviewed""")
	int supersede(@Param("id") UUID id, @Param("userId") UUID userId, @Param("reviewed") long reviewed,
			@Param("now") java.time.Instant now);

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
