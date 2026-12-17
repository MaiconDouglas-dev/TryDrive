package br.dev.deliveryintelligence.addresses.api;

import io.swagger.v3.oas.annotations.responses.ApiResponse;
import java.math.BigDecimal;
import java.time.Instant;
import java.util.List;
import java.util.UUID;

import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import br.dev.deliveryintelligence.addresses.application.AddressMemoryService;
import br.dev.deliveryintelligence.addresses.domain.AddressMemory;
import br.dev.deliveryintelligence.platform.CurrentUser;

/** Memória privada de localização do usuário (US-701). Nunca compartilhada entre usuários. */
@RestController
@RequestMapping("/api/v1/address-memory")
class AddressMemoryController {

	private final AddressMemoryService service;

	AddressMemoryController(AddressMemoryService service) {
		this.service = service;
	}

	/** {@code addressKey}: logradouro + número + CEP/cidade normalizados (é dado do próprio usuário). */
	record MemoryView(UUID id, String addressKey, BigDecimal lat, BigDecimal lng, String entrance,
			AddressMemory.Source source, BigDecimal snapM, int uses, Instant createdAt, Instant updatedAt) {

		static MemoryView of(AddressMemory m) {
			return new MemoryView(m.getId(), m.getAddressKey(), m.getLat(), m.getLng(), m.getEntrance(), m.getSource(),
					m.getSnapM(), m.getUses(), m.getCreatedAt(), m.getUpdatedAt());
		}
	}

	@GetMapping
	List<MemoryView> list(CurrentUser user) {
		return service.list(user.id()).stream().map(MemoryView::of).toList();
	}

	@ApiResponse(responseCode = "204", description = "Memória excluída.")
	@DeleteMapping("/{id}")
	ResponseEntity<Void> delete(CurrentUser user, @PathVariable UUID id) {
		service.delete(user.id(), id);
		return ResponseEntity.noContent().build();
	}

}
