package br.dev.deliveryintelligence.addresses.infra;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

import org.springframework.data.repository.Repository;

import br.dev.deliveryintelligence.addresses.domain.AddressMemory;

/** Só buscas com o dono (anti-BOLA por construção). */
public interface AddressMemoryRepository extends Repository<AddressMemory, UUID> {

	Optional<AddressMemory> findByUserIdAndAddressKeyAndInvalidatedAtIsNull(UUID userId, String addressKey);

	Optional<AddressMemory> findByIdAndUserId(UUID id, UUID userId);

	List<AddressMemory> findAllByUserIdAndInvalidatedAtIsNullOrderByUpdatedAtDesc(UUID userId);

	AddressMemory saveAndFlush(AddressMemory memory);

	void delete(AddressMemory memory);

}
