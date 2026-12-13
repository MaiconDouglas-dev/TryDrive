package br.dev.deliveryintelligence.routes.domain;

import java.math.BigDecimal;

import jakarta.persistence.Column;
import jakarta.persistence.Embeddable;

import br.dev.deliveryintelligence.platform.InvalidInputException;

/**
 * Coordenada WGS84 com rótulo. Colunas numéricas em vez de {@code geography}: o roteamento (Fase 2) consome
 * lat/lng; o tipo PostGIS entra quando houver consulta espacial (ver handoff do ciclo 5).
 */
@Embeddable
public record GeoPoint(@Column(precision = 9, scale = 6) BigDecimal lat, @Column(precision = 9, scale = 6) BigDecimal lng,
		String label) {

	public static GeoPoint of(BigDecimal lat, BigDecimal lng, String label, String field) {
		InvalidInputException.check(lat != null && lng != null, field, "Latitude e longitude obrigatórias.");
		InvalidInputException.check(lat.compareTo(BigDecimal.valueOf(-90)) >= 0 && lat.compareTo(BigDecimal.valueOf(90)) <= 0,
				field, "Latitude fora da faixa.");
		InvalidInputException.check(lng.compareTo(BigDecimal.valueOf(-180)) >= 0 && lng.compareTo(BigDecimal.valueOf(180)) <= 0,
				field, "Longitude fora da faixa.");
		InvalidInputException.check(lat.stripTrailingZeros().scale() <= 6 && lng.stripTrailingZeros().scale() <= 6, field,
				"Até 6 casas decimais.");
		String clean = label == null || label.isBlank() ? null : label.strip();
		InvalidInputException.check(clean == null || clean.length() <= 120, field, "Rótulo com até 120 caracteres.");
		InvalidInputException.check(clean == null || clean.codePoints().noneMatch(Character::isISOControl), field,
				"Caracteres inválidos.");
		return new GeoPoint(lat.setScale(6, java.math.RoundingMode.UNNECESSARY),
				lng.setScale(6, java.math.RoundingMode.UNNECESSARY), clean);
	}

}
