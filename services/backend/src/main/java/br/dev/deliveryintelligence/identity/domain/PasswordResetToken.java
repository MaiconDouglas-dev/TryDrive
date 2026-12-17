package br.dev.deliveryintelligence.identity.domain;

import java.time.Instant;
import java.util.UUID;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

/**
 * Token de recuperação de senha: opaco (256 bits), de uso único e com validade curta. Só o hash SHA-256 é guardado;
 * o valor existe apenas no e-mail enviado ao titular da conta.
 */
@Entity
@Table(name = "password_reset_token")
public class PasswordResetToken {

	@Id
	private UUID id;

	@Column(name = "user_id", nullable = false)
	private UUID userId;

	@Column(name = "token_hash", nullable = false, length = 64)
	private String tokenHash;

	@Column(name = "created_at", nullable = false)
	private Instant createdAt;

	@Column(name = "expires_at", nullable = false)
	private Instant expiresAt;

	@Column(name = "used_at")
	private Instant usedAt;

	protected PasswordResetToken() {
	}

	public static PasswordResetToken issue(UUID id, UUID userId, String tokenHash, Instant now, Instant expiresAt) {
		PasswordResetToken token = new PasswordResetToken();
		token.id = id;
		token.userId = userId;
		token.tokenHash = tokenHash;
		token.createdAt = now;
		token.expiresAt = expiresAt;
		return token;
	}

	public boolean isUsed() {
		return usedAt != null;
	}

	public boolean isExpired(Instant now) {
		return !now.isBefore(expiresAt);
	}

	public void markUsed(Instant now) {
		if (usedAt == null) {
			usedAt = now;
		}
	}

	public UUID getUserId() {
		return userId;
	}

	public Instant getExpiresAt() {
		return expiresAt;
	}

}
