package br.dev.deliveryintelligence.routes.infra;

import java.util.Optional;
import java.util.UUID;

import org.springframework.data.repository.Repository;

import br.dev.deliveryintelligence.routes.domain.DeliveryEvent;

public interface DeliveryEventRepository extends Repository<DeliveryEvent, UUID> {

	Optional<DeliveryEvent> findByUserIdAndIdempotencyKey(UUID userId, String idempotencyKey);

	DeliveryEvent saveAndFlush(DeliveryEvent event);

}
