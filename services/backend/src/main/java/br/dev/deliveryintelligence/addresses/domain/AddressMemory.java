package br.dev.deliveryintelligence.addresses.domain;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.UUID;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

/**
 * Memória PRIVADA de localização (US-701, CTO REVIEW 005 Missão 3): ponto e entrada que o próprio usuário confirmou
 * para um endereço. Nunca é compartilhada nem consultada para outro usuário. Uma memória ativa por chave; substituir
 * invalida a anterior.
 */
@Entity
@Table(name = "address_memory")
public class AddressMemory {

	public enum Source {

		CANDIDATE, MANUAL

	}

	@Id
	private UUID id;

	@Column(name = "user_id", nullable = false, updatable = false)
	private UUID userId;

	@Column(name = "address_key", nullable = false, length = 400, updatable = false)
	private String addressKey;

	/** Complemento normalizado de quando foi lembrada; outro complemento = só sugestão (CTO REVIEW 006). */
	@Column(name = "complement_key", nullable = false, length = 200, updatable = false)
	private String complementKey = "";

	@Column(nullable = false, precision = 9, scale = 6)
	private BigDecimal lat;

	@Column(nullable = false, precision = 9, scale = 6)
	private BigDecimal lng;

	@Column(length = 200)
	private String entrance;

	@Enumerated(EnumType.STRING)
	@Column(nullable = false, length = 12)
	private Source source;

	@Column(name = "snap_m", precision = 9, scale = 1)
	private BigDecimal snapM;

	@Column(nullable = false)
	private int uses;

	@Column(name = "created_at", nullable = false, updatable = false)
	private Instant createdAt;

	@Column(name = "updated_at", nullable = false)
	private Instant updatedAt;

	@Column(name = "invalidated_at")
	private Instant invalidatedAt;

	protected AddressMemory() {
	}

	public static AddressMemory of(UUID id, UUID userId, String addressKey, String complementKey, BigDecimal lat,
			BigDecimal lng, String entrance, Source source, BigDecimal snapM, Instant now) {
		AddressMemory m = new AddressMemory();
		m.id = id;
		m.userId = userId;
		m.addressKey = addressKey;
		m.complementKey = complementKey == null ? "" : complementKey;
		m.lat = lat;
		m.lng = lng;
		m.entrance = entrance;
		m.source = source;
		m.snapM = snapM;
		m.createdAt = now;
		m.updatedAt = now;
		return m;
	}

	public void invalidate(Instant now) {
		if (invalidatedAt == null) {
			invalidatedAt = now;
			updatedAt = now;
		}
	}

	public void used(Instant now) {
		uses++;
		updatedAt = now;
	}

	public UUID getId() {
		return id;
	}

	public UUID getUserId() {
		return userId;
	}

	public String getAddressKey() {
		return addressKey;
	}

	public BigDecimal getLat() {
		return lat;
	}

	public BigDecimal getLng() {
		return lng;
	}

	public String getComplementKey() {
		return complementKey;
	}

	public String getEntrance() {
		return entrance;
	}

	public Source getSource() {
		return source;
	}

	public BigDecimal getSnapM() {
		return snapM;
	}

	public int getUses() {
		return uses;
	}

	public Instant getCreatedAt() {
		return createdAt;
	}

	public Instant getUpdatedAt() {
		return updatedAt;
	}

	public Instant getInvalidatedAt() {
		return invalidatedAt;
	}

}
