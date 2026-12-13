package br.dev.deliveryintelligence.addresses.infra;

import java.util.Optional;
import java.util.UUID;

import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.repository.Repository;

import br.dev.deliveryintelligence.addresses.domain.ImportBatch;

/** Só buscas com o dono (anti-BOLA por construção, como em VehicleRepository). */
public interface ImportBatchRepository extends Repository<ImportBatch, UUID> {

	/** Linhas carregadas na mesma consulta: a resposta é montada fora da transação (open-in-view desligado). */
	@EntityGraph(attributePaths = "lines")
	Optional<ImportBatch> findByIdAndUserId(UUID id, UUID userId);

	ImportBatch saveAndFlush(ImportBatch batch);

}
