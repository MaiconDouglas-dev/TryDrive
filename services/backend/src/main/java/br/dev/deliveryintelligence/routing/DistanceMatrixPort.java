package br.dev.deliveryintelligence.routing;

import java.util.List;

/** Porta de matriz distância/duração (ADR-0004). A ordem da matriz é a ordem dos pontos recebidos. */
public interface DistanceMatrixPort {

	/**
	 * @throws RoutingUnavailableException motor fora do ar, tempo esgotado ou pedido recusado
	 * @throws IllegalArgumentException menos de 2 pontos ou acima do limite configurado
	 */
	TravelMatrix matrix(List<Coordinate> points);

}
