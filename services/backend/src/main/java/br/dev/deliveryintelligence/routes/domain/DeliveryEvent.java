package br.dev.deliveryintelligence.routes.domain;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.UUID;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

import org.hibernate.annotations.Immutable;

/**
 * Histórico append-only de transições. Guarda o horário do dispositivo (ação offline) e o do servidor. Base do
 * Address Intelligence e do Predictive Delivery.
 */
@Entity
@Immutable
@Table(name = "delivery_event")
public class DeliveryEvent {

	@Id
	private UUID id;

	@Column(name = "parcel_id", nullable = false)
	private UUID parcelId;

	@Column(name = "user_id", nullable = false)
	private UUID userId;

	@Enumerated(EnumType.STRING)
	@Column(name = "from_status", nullable = false, length = 12)
	private ParcelStatus fromStatus;

	@Enumerated(EnumType.STRING)
	@Column(name = "to_status", nullable = false, length = 12)
	private ParcelStatus toStatus;

	@Enumerated(EnumType.STRING)
	@Column(length = 30)
	private FailureReason reason;

	@Column(name = "device_time", nullable = false)
	private Instant deviceTime;

	@Column(name = "server_time", nullable = false)
	private Instant serverTime;

	@Column(precision = 9, scale = 6)
	private BigDecimal lat;

	@Column(precision = 9, scale = 6)
	private BigDecimal lng;

	@Column(name = "idempotency_key", length = 100)
	private String idempotencyKey;

	/** SHA-256 do conteúdo do pedido: a mesma chave com conteúdo diferente é conflito, não repetição. */
	@Column(name = "request_fingerprint", length = 64)
	private String requestFingerprint;

	protected DeliveryEvent() {
	}

	public static DeliveryEvent record(UUID id, UUID parcelId, UUID userId, ParcelStatus from, ParcelStatus to,
			FailureReason reason, Instant deviceTime, Instant serverTime, GeoPoint location, String idempotencyKey,
			String requestFingerprint) {
		DeliveryEvent e = new DeliveryEvent();
		e.id = id;
		e.parcelId = parcelId;
		e.userId = userId;
		e.fromStatus = from;
		e.toStatus = to;
		e.reason = reason;
		e.deviceTime = deviceTime;
		e.serverTime = serverTime;
		e.lat = location == null ? null : location.lat();
		e.lng = location == null ? null : location.lng();
		e.idempotencyKey = idempotencyKey;
		e.requestFingerprint = requestFingerprint;
		return e;
	}

	public UUID getId() {
		return id;
	}

	public UUID getParcelId() {
		return parcelId;
	}

	public ParcelStatus getFromStatus() {
		return fromStatus;
	}

	public ParcelStatus getToStatus() {
		return toStatus;
	}

	public FailureReason getReason() {
		return reason;
	}

	public Instant getDeviceTime() {
		return deviceTime;
	}

	public String getRequestFingerprint() {
		return requestFingerprint;
	}

	public Instant getServerTime() {
		return serverTime;
	}

}
