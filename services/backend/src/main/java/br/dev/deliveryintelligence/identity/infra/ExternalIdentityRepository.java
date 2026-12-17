package br.dev.deliveryintelligence.identity.infra;

import java.util.Optional;
import java.util.UUID;

import br.dev.deliveryintelligence.identity.domain.ExternalIdentity;
import br.dev.deliveryintelligence.identity.domain.ExternalIdentity.Provider;

import org.springframework.data.jpa.repository.JpaRepository;

public interface ExternalIdentityRepository extends JpaRepository<ExternalIdentity, UUID> {

	Optional<ExternalIdentity> findByProviderAndSubject(Provider provider, String subject);

	java.util.List<ExternalIdentity> findByUserIdOrderByCreatedAt(UUID userId);

	Optional<ExternalIdentity> findByUserIdAndProvider(UUID userId, Provider provider);

}
