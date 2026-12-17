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

import br.dev.deliveryintelligence.identity.domain.RefreshToken.RevokeReason;

/**
 * Sessão de um aparelho: uma por login, com o mesmo id da família de refresh tokens. O access token carrega o id
 * (claim {@code sid}); a sessão revogada derruba também os access tokens já emitidos (CTO REVIEW 010, 1.2).
 */
@Entity
@Table(name = "auth_session")
public class AuthSession {

	public enum Platform { ANDROID, IOS, OTHER }

	@Id
	private UUID id;

	@Column(name = "user_id", nullable = false)
	private UUID userId;

	@Column(name = "device_label", length = 100)
	private String deviceLabel;

	@Enumerated(EnumType.STRING)
	@Column(length = 10)
	private Platform platform;

	@Column(name = "created_at", nullable = false)
	private Instant createdAt;

	@Column(name = "last_seen_at", nullable = false)
	private Instant lastSeenAt;

	@Column(name = "reauthenticated_at")
	private Instant reauthenticatedAt;

	@Column(name = "revoked_at")
	private Instant revokedAt;

	@Enumerated(EnumType.STRING)
	@Column(name = "revoke_reason", length = 20)
	private RevokeReason revokeReason;

	@Version
	private Long version;

	protected AuthSession() {
	}

	/** Login: abrir a sessão já é uma prova de posse da conta (vale como autenticação recente). */
	public static AuthSession open(UUID id, UUID userId, String deviceLabel, Platform platform, Instant now) {
		AuthSession session = new AuthSession();
		session.id = id;
		session.userId = userId;
		session.deviceLabel = deviceLabel;
		session.platform = platform;
		session.createdAt = now;
		session.lastSeenAt = now;
		session.reauthenticatedAt = now;
		return session;
	}

	public boolean isActive() {
		return revokedAt == null;
	}

	public void seen(Instant now) {
		this.lastSeenAt = now;
	}

	public void reauthenticated(Instant now) {
		this.reauthenticatedAt = now;
	}

	public boolean reauthenticatedSince(Instant limit) {
		return reauthenticatedAt != null && !reauthenticatedAt.isBefore(limit);
	}

	public UUID getId() {
		return id;
	}

	public UUID getUserId() {
		return userId;
	}

	public String getDeviceLabel() {
		return deviceLabel;
	}

	public Platform getPlatform() {
		return platform;
	}

	public Instant getCreatedAt() {
		return createdAt;
	}

	public Instant getLastSeenAt() {
		return lastSeenAt;
	}

}
