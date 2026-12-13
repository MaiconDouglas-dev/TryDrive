package br.dev.deliveryintelligence.routing;

/** Ponto WGS84. Contém localização de destinatários: nunca registrar em log. */
public record Coordinate(double lat, double lng) {

	public Coordinate {
		if (!(lat >= -90 && lat <= 90) || !(lng >= -180 && lng <= 180)) {
			throw new IllegalArgumentException("Coordenada fora da faixa");
		}
	}

	@Override
	public String toString() {
		return "Coordinate[***]";
	}

}
