package br.dev.deliveryintelligence.identity.domain;

import java.time.Instant;
import java.util.UUID;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

/** Vínculo de uma conta com um provedor externo, pelo identificador estável ({@code sub}) do provedor. */
@Entity
@Table(name = "external_identity")
public class ExternalIdentity {

	public enum Provider { GOOGLE, APPLE }

	@Id
	private UUID id;

	@Column(name = "user_id", nullable = false)
	private UUID userId;

	@Enumerated(EnumType.STRING)
	@Column(nullable = false, length = 20)
	private Provider provider;

	@Column(nullable = false, length = 255)
	private String subject;

	@Column(name = "private_relay_email", nullable = false)
	private boolean privateRelayEmail;

	@Column(name = "created_at", nullable = false)
	private Instant createdAt;

	@Column(name = "last_login_at", nullable = false)
	private Instant lastLoginAt;

	protected ExternalIdentity() {
	}

	public static ExternalIdentity link(UUID id, UUID userId, Provider provider, String subject,
			boolean privateRelayEmail, Instant now) {
		ExternalIdentity identity = new ExternalIdentity();
		identity.id = id;
		identity.userId = userId;
		identity.provider = provider;
		identity.subject = subject;
		identity.privateRelayEmail = privateRelayEmail;
		identity.createdAt = now;
		identity.lastLoginAt = now;
		return identity;
	}

	public void loggedIn(Instant now) {
		this.lastLoginAt = now;
	}

	public UUID getUserId() {
		return userId;
	}

	public Provider getProvider() {
		return provider;
	}

	public String getSubject() {
		return subject;
	}

	public boolean isPrivateRelayEmail() {
		return privateRelayEmail;
	}

	public Instant getCreatedAt() {
		return createdAt;
	}

	public Instant getLastLoginAt() {
		return lastLoginAt;
	}

}
