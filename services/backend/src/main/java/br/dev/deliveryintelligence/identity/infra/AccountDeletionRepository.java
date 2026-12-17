package br.dev.deliveryintelligence.identity.infra;

import java.time.Instant;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import br.dev.deliveryintelligence.identity.domain.AccountDeletion;

public interface AccountDeletionRepository extends JpaRepository<AccountDeletion, UUID> {

	Optional<AccountDeletion> findByUserId(UUID userId);

	@Query("""
			select d.userId from AccountDeletion d where d.status = 'PENDING' and d.purgeAfter <= :now
			order by d.purgeAfter""")
	List<UUID> findDue(@Param("now") Instant now);

}
