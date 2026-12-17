package br.dev.deliveryintelligence.identity.domain;

import java.time.Instant;
import java.util.UUID;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

/**
 * Pedido de exclusão de conta. Guarda só o id aleatório da conta e datas (nenhum e-mail ou dado da conta), e
 * sobrevive à remoção como comprovante de que o pedido foi cumprido.
 */
@Entity
@Table(name = "account_deletion")
public class AccountDeletion {

	public enum Status { PENDING, COMPLETED }

	/** Resultado da revogação do vínculo na Apple (TN3194). */
	public enum AppleRevocation {
		/** A conta não tinha "Entrar com Apple". */
		NOT_APPLICABLE,
		REVOKED,
		/** Sem credenciais de servidor da Apple configuradas: o usuário revoga nos Ajustes do iPhone. */
		NOT_CONFIGURED,
		FAILED
	}

	@Id
	private UUID id;

	@Column(name = "user_id", nullable = false)
	private UUID userId;

	@Enumerated(EnumType.STRING)
	@Column(nullable = false, length = 20)
	private Status status;

	@Column(name = "requested_at", nullable = false)
	private Instant requestedAt;

	@Column(name = "purge_after", nullable = false)
	private Instant purgeAfter;

	@Column(name = "completed_at")
	private Instant completedAt;

	@Column(nullable = false)
	private int attempts;

	@Enumerated(EnumType.STRING)
	@Column(name = "apple_revocation", nullable = false, length = 20)
	private AppleRevocation appleRevocation;

	protected AccountDeletion() {
	}

	public static AccountDeletion request(UUID id, UUID userId, Instant now, Instant purgeAfter,
			AppleRevocation appleRevocation) {
		AccountDeletion deletion = new AccountDeletion();
		deletion.id = id;
		deletion.userId = userId;
		deletion.status = Status.PENDING;
		deletion.requestedAt = now;
		deletion.purgeAfter = purgeAfter;
		deletion.appleRevocation = appleRevocation;
		return deletion;
	}

	public void attempted() {
		this.attempts++;
	}

	public void completed(Instant now) {
		this.status = Status.COMPLETED;
		this.completedAt = now;
	}

	public UUID getUserId() {
		return userId;
	}

	public Status getStatus() {
		return status;
	}

	public Instant getRequestedAt() {
		return requestedAt;
	}

	public Instant getPurgeAfter() {
		return purgeAfter;
	}

	public Instant getCompletedAt() {
		return completedAt;
	}

	public AppleRevocation getAppleRevocation() {
		return appleRevocation;
	}

}
