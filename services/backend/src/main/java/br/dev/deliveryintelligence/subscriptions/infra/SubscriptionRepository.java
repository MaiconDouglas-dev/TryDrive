package br.dev.deliveryintelligence.subscriptions.infra;

import java.util.Optional;
import java.util.UUID;

import org.springframework.data.repository.Repository;

import br.dev.deliveryintelligence.subscriptions.domain.Subscription;

public interface SubscriptionRepository extends Repository<Subscription, UUID> {

	Optional<Subscription> findByUserIdAndStatus(UUID userId, Subscription.Status status);

}
