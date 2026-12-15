package br.dev.deliveryintelligence.addresses.domain;

import java.math.BigDecimal;
import java.util.List;
import java.util.UUID;

import jakarta.persistence.Column;
import jakarta.persistence.Embeddable;

/** Candidato de localização de uma linha (vem do geocodificador; o usuário pode escolher). */
@Embeddable
public class LineCandidate {

	@Column(name = "user_id", nullable = false)
	private UUID userId;

	@Column(nullable = false)
	private short rank;

	@Column(nullable = false, precision = 9, scale = 6)
	private BigDecimal lat;

	@Column(nullable = false, precision = 9, scale = 6)
	private BigDecimal lng;

	@Column(nullable = false, length = 20)
	private String precision;

	@Column(nullable = false, precision = 4, scale = 3)
	private BigDecimal confidence;

	@Column(name = "matched_street", length = 300)
	private String matchedStreet;

	@Column(name = "matched_number")
	private Integer matchedNumber;

	@Column(name = "postal_code", length = 8)
	private String postalCode;

	@Column(length = 300)
	private String locality;

	@Column(nullable = false, columnDefinition = "varchar(40)[]")
	private String[] reasons = new String[0];

	@Column(nullable = false, length = 40)
	private String provider;

	protected LineCandidate() {
	}

	public LineCandidate(UUID userId, int rank, double lat, double lng, String precision, double confidence,
			String matchedStreet, Integer matchedNumber, String postalCode, String locality, List<String> reasons,
			String provider) {
		this.userId = userId;
		this.rank = (short) rank;
		this.lat = GeoValues.coordinate(lat);
		this.lng = GeoValues.coordinate(lng);
		this.precision = precision;
		this.confidence = GeoValues.confidence(confidence);
		this.matchedStreet = matchedStreet;
		this.matchedNumber = matchedNumber;
		this.postalCode = postalCode != null && postalCode.matches("[0-9]{8}") ? postalCode : null;
		this.locality = locality;
		this.reasons = reasons.toArray(String[]::new);
		this.provider = provider;
	}

	public int getRank() {
		return rank;
	}

	public BigDecimal getLat() {
		return lat;
	}

	public BigDecimal getLng() {
		return lng;
	}

	public String getPrecision() {
		return precision;
	}

	public BigDecimal getConfidence() {
		return confidence;
	}

	public String getMatchedStreet() {
		return matchedStreet;
	}

	public Integer getMatchedNumber() {
		return matchedNumber;
	}

	public String getPostalCode() {
		return postalCode;
	}

	public String getLocality() {
		return locality;
	}

	public List<String> getReasons() {
		return List.of(reasons);
	}

	public String getProvider() {
		return provider;
	}

}
