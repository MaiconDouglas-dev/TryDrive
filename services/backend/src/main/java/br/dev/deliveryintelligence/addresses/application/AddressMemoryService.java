package br.dev.deliveryintelligence.addresses.application;

import java.util.List;
import java.util.UUID;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import br.dev.deliveryintelligence.addresses.domain.AddressMemory;
import br.dev.deliveryintelligence.addresses.infra.AddressMemoryRepository;
import br.dev.deliveryintelligence.platform.NotFoundException;

/** Memória privada de localização: só o dono lista e apaga. Apagar é definitivo (LGPD). */
@Service
public class AddressMemoryService {

	private final AddressMemoryRepository memories;

	AddressMemoryService(AddressMemoryRepository memories) {
		this.memories = memories;
	}

	@Transactional(readOnly = true)
	public List<AddressMemory> list(UUID userId) {
		return memories.findAllByUserIdAndInvalidatedAtIsNullOrderByUpdatedAtDesc(userId);
	}

	/** Memória errada: apagada de vez. Próximas importações voltam ao geocodificador. */
	@Transactional
	public void delete(UUID userId, UUID memoryId) {
		memories.delete(memories.findByIdAndUserId(memoryId, userId).orElseThrow(() -> new NotFoundException("Memory")));
	}

}
