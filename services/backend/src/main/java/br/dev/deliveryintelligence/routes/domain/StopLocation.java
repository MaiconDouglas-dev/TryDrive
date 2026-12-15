package br.dev.deliveryintelligence.routes.domain;

import java.math.BigDecimal;

/**
 * Ponto de uma parada e de onde veio. Dado de localização de destinatário: nunca logar.
 * @param precision ROOFTOP, ROOFTOP_ESTIMATED, STREET_SEGMENT…, MANUAL ou USER_MEMORY
 * @param source GEOCODER, CANDIDATE, MANUAL ou MEMORY
 */
public record StopLocation(BigDecimal lat, BigDecimal lng, String precision, String source, String entrance) {

	/** Precisão de imóvel (ou ponto confirmado pelo usuário). */
	public boolean isBuilding() {
		return precision != null && switch (precision) {
			case "ROOFTOP", "MANUAL", "USER_MEMORY" -> true;
			default -> false;
		};
	}

	/** Distância aproximada (haversine), só para decidir junção de encomendas, nunca como métrica de rota. */
	public double metersTo(StopLocation other) {
		double r = 6_371_000;
		double a1 = Math.toRadians(lat.doubleValue());
		double a2 = Math.toRadians(other.lat.doubleValue());
		double dLat = a2 - a1;
		double dLng = Math.toRadians(other.lng.doubleValue() - lng.doubleValue());
		double h = Math.pow(Math.sin(dLat / 2), 2) + Math.cos(a1) * Math.cos(a2) * Math.pow(Math.sin(dLng / 2), 2);
		return 2 * r * Math.asin(Math.sqrt(h));
	}

	@Override
	public String toString() {
		return "StopLocation[" + precision + "]";
	}

}
