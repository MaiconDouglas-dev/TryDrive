package br.dev.deliveryintelligence.subscriptions.domain;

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
 * Vínculo usuário → plano por um período. No MVP só existe origem MANUAL (concedida por operação); STORE e PSP
 * chegam com pagamentos na Fase 5. Não há endpoint para o usuário criar a própria assinatura.
 */
@Entity
@Table(name = "subscription")
public class Subscription {

	public enum Status {

		ACTIVE, CANCELLED

	}

	public enum Source {

		MANUAL, STORE, PSP

	}

	@Id
	private UUID id;

	@Column(name = "user_id", nullable = false, updatable = false)
	private UUID userId;

	@Column(name = "plan_code", nullable = false, length = 20)
	private String planCode;

	@Enumerated(EnumType.STRING)
	@Column(nullable = false, length = 10)
	private Status status;

	@Column(name = "starts_at", nullable = false)
	private Instant startsAt;

	@Column(name = "ends_at")
	private Instant endsAt;

	@Enumerated(EnumType.STRING)
	@Column(nullable = false, length = 10)
	private Source source;

	@Column(name = "created_at", nullable = false, updatable = false)
	private Instant createdAt;

	@Version
	private Long version;

	protected Subscription() {
	}

	/** Vigente: ativa, já começou e não terminou. */
	public boolean isInEffect(Instant now) {
		return status == Status.ACTIVE && !now.isBefore(startsAt) && (endsAt == null || now.isBefore(endsAt));
	}

	public String getPlanCode() {
		return planCode;
	}

	public Instant getEndsAt() {
		return endsAt;
	}

}
