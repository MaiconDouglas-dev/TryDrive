package br.dev.deliveryintelligence.routing;

import java.util.List;

/**
 * Percurso viário pelos pontos na ordem dada.
 *
 * @param geometryPolyline6 linha completa codificada em Encoded Polyline com precisão 1e-6 (formato do OSRM
 * {@code polyline6}); para o mapa do app. Contém o trajeto do entregador: dado pessoal, nunca em log.
 * @param legs um trecho por par de pontos consecutivos
 * @param snapDistanceMeters deslocamento de cada ponto até a via
 */
public record RoutePath(long distanceMeters, long durationSeconds, String geometryPolyline6, List<Leg> legs,
		long[] snapDistanceMeters, String provider, boolean freeFlow) {

	public record Leg(long distanceMeters, long durationSeconds) {
	}

	@Override
	public String toString() {
		return "RoutePath[distanceMeters=" + distanceMeters + ", durationSeconds=" + durationSeconds + ", legs="
				+ legs.size() + "]";
	}

}
