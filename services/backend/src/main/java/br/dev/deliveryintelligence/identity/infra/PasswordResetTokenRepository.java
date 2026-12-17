package br.dev.deliveryintelligence.identity.infra;

import java.time.Instant;
import java.util.Optional;
import java.util.UUID;

import br.dev.deliveryintelligence.identity.domain.PasswordResetToken;
import jakarta.persistence.LockModeType;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

public interface PasswordResetTokenRepository extends JpaRepository<PasswordResetToken, UUID> {

	/** Bloqueia a linha: duas redefinições simultâneas com o mesmo link não podem ambas passar. */
	@Lock(LockModeType.PESSIMISTIC_WRITE)
	@Query("select t from PasswordResetToken t where t.tokenHash = :hash")
	Optional<PasswordResetToken> findByTokenHashForUpdate(@Param("hash") String tokenHash);

	/** Um pedido novo (ou uma redefinição concluída) invalida os links anteriores ainda abertos. */
	@Modifying(flushAutomatically = true, clearAutomatically = true)
	@Query("update PasswordResetToken t set t.usedAt = :now where t.userId = :userId and t.usedAt is null")
	int invalidateOpen(@Param("userId") UUID userId, @Param("now") Instant now);

	/** Retenção: tokens vencidos ou usados não servem para nada depois do prazo. */
	@Modifying
	@Query("delete from PasswordResetToken t where t.expiresAt < :before")
	int deleteExpiredBefore(@Param("before") Instant before);

}
