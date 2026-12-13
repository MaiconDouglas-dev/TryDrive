package br.dev.deliveryintelligence.identity.infra;

import java.util.Optional;
import java.util.UUID;

import org.springframework.data.jpa.repository.JpaRepository;

import br.dev.deliveryintelligence.identity.domain.AppUser;

public interface AppUserRepository extends JpaRepository<AppUser, UUID> {

	Optional<AppUser> findByEmail(String normalizedEmail);

	boolean existsByEmail(String normalizedEmail);

}
