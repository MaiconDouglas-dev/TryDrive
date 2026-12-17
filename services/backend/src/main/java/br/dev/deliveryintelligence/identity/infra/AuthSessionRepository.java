package br.dev.deliveryintelligence.identity.infra;

import java.time.Instant;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import br.dev.deliveryintelligence.identity.domain.AuthSession;
import br.dev.deliveryintelligence.identity.domain.RefreshToken.RevokeReason;

public interface AuthSessionRepository extends JpaRepository<AuthSession, UUID> {

	/** Busca sempre filtrada pelo dono (anti-BOLA): sessão de outra conta é tratada como inexistente. */
	Optional<AuthSession> findByIdAndUserId(UUID id, UUID userId);

	@Query("""
			select s from AuthSession s where s.userId = :userId and s.revokedAt is null
			order by s.lastSeenAt desc""")
	List<AuthSession> findActiveByUser(@Param("userId") UUID userId);

	@Modifying(flushAutomatically = true, clearAutomatically = true)
	@Query("""
			update AuthSession s set s.revokedAt = :now, s.revokeReason = :reason
			where s.id = :id and s.revokedAt is null""")
	int revoke(@Param("id") UUID id, @Param("reason") RevokeReason reason, @Param("now") Instant now);

	/** Revoga todas as sessões ativas do usuário, menos {@code keep} (pode ser nulo). */
	@Modifying(flushAutomatically = true, clearAutomatically = true)
	@Query("""
			update AuthSession s set s.revokedAt = :now, s.revokeReason = :reason
			where s.userId = :userId and s.revokedAt is null and (:keep is null or s.id <> :keep)""")
	int revokeAllOfUser(@Param("userId") UUID userId, @Param("keep") UUID keep, @Param("reason") RevokeReason reason,
			@Param("now") Instant now);

}
