package br.dev.deliveryintelligence.identity.domain;

import java.time.Instant;
import java.util.UUID;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.Id;
import jakarta.persistence.Table;
import jakarta.persistence.Version;

/**
 * Refresh token opaco. Todos os tokens emitidos a partir de um mesmo login compartilham a
 * {@code familyId}; reapresentar um token já rotacionado revoga a família inteira (detecção de roubo).
 */
@Entity
@Table(name = "refresh_token")
public class RefreshToken {

	public enum RevokeReason {
		ROTATED, LOGOUT, LOGOUT_ALL, REUSE_DETECTED, USER_INACTIVE, PASSWORD_RESET, PASSWORD_CHANGED, REVOKED_BY_USER,
		ACCOUNT_DELETION
	}

	@Id
	private UUID id;

	@Column(name = "user_id", nullable = false)
	private UUID userId;

	@Column(name = "family_id", nullable = false)
	private UUID familyId;

	@Column(name = "token_hash", nullable = false, length = 64)
	private String tokenHash;

	@Column(name = "device_label", length = 100)
	private String deviceLabel;

	@Column(name = "issued_at", nullable = false)
	private Instant issuedAt;

	@Column(name = "expires_at", nullable = false)
	private Instant expiresAt;

	@Column(name = "revoked_at")
	private Instant revokedAt;

	@Enumerated(EnumType.STRING)
	@Column(name = "revoke_reason", length = 20)
	private RevokeReason revokeReason;

	@Column(name = "replaced_by")
	private UUID replacedBy;

	@Version
	private Long version;

	protected RefreshToken() {
	}

	public static RefreshToken issue(UUID id, UUID userId, UUID familyId, String tokenHash, String deviceLabel,
			Instant now, Instant expiresAt) {
		RefreshToken token = new RefreshToken();
		token.id = id;
		token.userId = userId;
		token.familyId = familyId;
		token.tokenHash = tokenHash;
		token.deviceLabel = deviceLabel;
		token.issuedAt = now;
		token.expiresAt = expiresAt;
		return token;
	}

	public boolean isUsable(Instant now) {
		return revokedAt == null && now.isBefore(expiresAt);
	}

	public boolean wasRotated() {
		return revokeReason == RevokeReason.ROTATED;
	}

	public void rotateTo(UUID successorId, Instant now) {
		revoke(RevokeReason.ROTATED, now);
		this.replacedBy = successorId;
	}

	public void revoke(RevokeReason reason, Instant now) {
		if (revokedAt == null) {
			this.revokedAt = now;
			this.revokeReason = reason;
		}
	}

	public UUID getId() {
		return id;
	}

	public UUID getUserId() {
		return userId;
	}

	public UUID getFamilyId() {
		return familyId;
	}

	public String getDeviceLabel() {
		return deviceLabel;
	}

	public Instant getRevokedAt() {
		return revokedAt;
	}

	public RevokeReason getRevokeReason() {
		return revokeReason;
	}

	public UUID getReplacedBy() {
		return replacedBy;
	}

}
