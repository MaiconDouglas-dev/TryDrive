package br.dev.deliveryintelligence.routing;

/**
 * Encaixe de um ponto na malha viária (OSRM {@code /nearest}). A distância até a via mais próxima indica se um pino
 * (geocodificado ou manual) é alcançável de carro — CTO REVIEW 005: pino manual também é validado.
 */
public interface SnapPort {

	/**
	 * @throws RoutingUnavailableException motor fora do ar ou pedido recusado
	 */
	Snap nearest(Coordinate point);

	/** @param distanceMeters distância do ponto até a via onde ele foi encaixado */
	record Snap(Coordinate snapped, double distanceMeters) {

		@Override
		public String toString() {
			return "Snap[" + Math.round(distanceMeters) + " m]"; // sem coordenadas
		}
	}

}
