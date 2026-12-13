package br.dev.deliveryintelligence.routes.domain;

import java.time.Instant;
import java.util.UUID;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.FetchType;
import jakarta.persistence.Id;
import jakarta.persistence.JoinColumn;
import jakarta.persistence.ManyToOne;
import jakarta.persistence.Table;
import jakarta.persistence.Version;

import br.dev.deliveryintelligence.platform.InvalidInputException;

/** Encomenda física. O estado de entrega vive aqui; o da parada é derivado. Sem dados do destinatário (minimização). */
@Entity
@Table(name = "parcel")
public class Parcel {

	@Id
	private UUID id;

	@ManyToOne(fetch = FetchType.LAZY, optional = false)
	@JoinColumn(name = "stop_id", nullable = false, updatable = false)
	private Stop stop;

	@Column(name = "route_id", nullable = false, updatable = false)
	private UUID routeId;

	@Column(name = "user_id", nullable = false, updatable = false)
	private UUID userId;

	@Column(name = "external_id", length = 60, updatable = false)
	private String externalId;

	@Column(length = 300, updatable = false)
	private String complement;

	@Enumerated(EnumType.STRING)
	@Column(nullable = false, length = 12)
	private ParcelStatus status;

	@Enumerated(EnumType.STRING)
	@Column(name = "failure_reason", length = 30)
	private FailureReason failureReason;

	@Column(name = "import_batch_id", updatable = false)
	private UUID importBatchId;

	@Column(name = "import_line_no", updatable = false)
	private Integer importLineNo;

	@Column(name = "created_at", nullable = false, updatable = false)
	private Instant createdAt;

	@Column(name = "updated_at", nullable = false)
	private Instant updatedAt;

	@Version
	private Long version;

	protected Parcel() {
	}

	static Parcel create(UUID id, Stop stop, String externalId, String complement, UUID batchId, Integer lineNo,
			Instant now) {
		Parcel p = new Parcel();
		p.id = id;
		p.stop = stop;
		p.routeId = stop.getRoute().getId();
		p.userId = stop.getRoute().getUserId();
		p.externalId = externalId;
		p.complement = complement;
		p.status = ParcelStatus.PENDING;
		p.importBatchId = batchId;
		p.importLineNo = lineNo;
		p.createdAt = now;
		p.updatedAt = now;
		return p;
	}

	/**
	 * Aplica a transição e devolve o estado anterior. Frustrada exige motivo; motivo só vale para frustrada ou
	 * cancelada. Sair de FAILED limpa o motivo.
	 */
	public ParcelStatus transitionTo(ParcelStatus target, FailureReason reason, Instant now) {
		InvalidInputException.check(target != null, "to", "Obrigatório.");
		if (!status.canMoveTo(target)) {
			throw new InvalidTransitionException();
		}
		InvalidInputException.check(target != ParcelStatus.FAILED || reason != null, "reason",
				"Informe o motivo da entrega frustrada.");
		InvalidInputException.check(reason == null || target == ParcelStatus.FAILED || target == ParcelStatus.CANCELLED,
				"reason", "Motivo só para FAILED ou CANCELLED.");
		ParcelStatus previous = status;
		status = target;
		failureReason = reason;
		updatedAt = now;
		return previous;
	}

	public UUID getId() {
		return id;
	}

	public Stop getStop() {
		return stop;
	}

	public UUID getRouteId() {
		return routeId;
	}

	public String getExternalId() {
		return externalId;
	}

	public String getComplement() {
		return complement;
	}

	public ParcelStatus getStatus() {
		return status;
	}

	public FailureReason getFailureReason() {
		return failureReason;
	}

	public Long getVersion() {
		return version;
	}

}
