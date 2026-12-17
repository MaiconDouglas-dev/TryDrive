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

@Entity
@Table(name = "app_user")
public class AppUser {

	@Id
	private UUID id;

	@Column(nullable = false, length = EmailAddress.MAX_LENGTH)
	private String email;

	/** Nulo em conta criada por login social sem senha definida. */
	@Column(name = "password_hash")
	private String passwordHash;

	@Enumerated(EnumType.STRING)
	@Column(nullable = false, length = 20)
	private UserStatus status;

	@Column(name = "email_verified_at")
	private Instant emailVerifiedAt;

	@Column(name = "created_at", nullable = false)
	private Instant createdAt;

	@Column(name = "updated_at", nullable = false)
	private Instant updatedAt;

	@Version
	private Long version;

	protected AppUser() {
	}

	public static AppUser register(UUID id, EmailAddress email, String passwordHash, Instant now) {
		AppUser user = new AppUser();
		user.id = id;
		user.email = email.value();
		user.passwordHash = passwordHash;
		user.status = UserStatus.ACTIVE;
		user.createdAt = now;
		user.updatedAt = now;
		return user;
	}

	/** Conta criada por login social: e-mail já verificado pelo provedor, sem senha. */
	public static AppUser registerFederated(UUID id, EmailAddress email, Instant now) {
		AppUser user = new AppUser();
		user.id = id;
		user.email = email.value();
		user.status = UserStatus.ACTIVE;
		user.emailVerifiedAt = now;
		user.createdAt = now;
		user.updatedAt = now;
		return user;
	}

	public boolean hasPassword() {
		return passwordHash != null;
	}

	public boolean isActive() {
		return status == UserStatus.ACTIVE;
	}

	/** Re-hash transparente quando o algoritmo/parâmetros padrão evoluem. */
	public void replacePasswordHash(String newHash, Instant now) {
		this.passwordHash = newHash;
		this.updatedAt = now;
	}

	/** Bloqueia a conta para exclusão: não entra, não renova e os access tokens deixam de valer. */
	public void requestDeletion(Instant now) {
		this.status = UserStatus.DELETION_PENDING;
		this.updatedAt = now;
	}

	public Instant getCreatedAt() {
		return createdAt;
	}

	public Instant getEmailVerifiedAt() {
		return emailVerifiedAt;
	}

	public String getEmail() {
		return email;
	}

	public UUID getId() {
		return id;
	}

	public String getPasswordHash() {
		return passwordHash;
	}

	public UserStatus getStatus() {
		return status;
	}

}
