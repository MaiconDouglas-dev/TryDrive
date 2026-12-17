package br.dev.deliveryintelligence.identity.infra;

import java.time.Instant;
import java.util.Optional;
import java.util.UUID;

import jakarta.persistence.LockModeType;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import br.dev.deliveryintelligence.identity.domain.RefreshToken;
import br.dev.deliveryintelligence.identity.domain.RefreshToken.RevokeReason;

public interface RefreshTokenRepository extends JpaRepository<RefreshToken, UUID> {

	/** Bloqueia a linha: duas renovações simultâneas do mesmo token não podem emitir dois sucessores. */
	@Lock(LockModeType.PESSIMISTIC_WRITE)
	@Query("select t from RefreshToken t where t.tokenHash = :hash")
	Optional<RefreshToken> findByTokenHashForUpdate(@Param("hash") String tokenHash);

	@Modifying(flushAutomatically = true, clearAutomatically = true)
	@Query("""
			update RefreshToken t set t.revokedAt = :now, t.revokeReason = :reason
			where t.familyId = :familyId and t.revokedAt is null""")
	int revokeFamily(@Param("familyId") UUID familyId, @Param("reason") RevokeReason reason, @Param("now") Instant now);

	@Modifying(flushAutomatically = true, clearAutomatically = true)
	@Query("""
			update RefreshToken t set t.revokedAt = :now, t.revokeReason = :reason
			where t.userId = :userId and t.revokedAt is null""")
	int revokeAllOfUser(@Param("userId") UUID userId, @Param("reason") RevokeReason reason, @Param("now") Instant now);

	@Modifying(flushAutomatically = true, clearAutomatically = true)
	@Query("""
			update RefreshToken t set t.revokedAt = :now, t.revokeReason = :reason
			where t.userId = :userId and t.revokedAt is null and t.familyId <> :keepFamily""")
	int revokeAllOfUserExcept(@Param("userId") UUID userId, @Param("keepFamily") UUID keepFamily,
			@Param("reason") RevokeReason reason, @Param("now") Instant now);

}
