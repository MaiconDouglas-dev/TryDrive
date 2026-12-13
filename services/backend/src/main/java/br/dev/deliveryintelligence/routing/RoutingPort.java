package br.dev.deliveryintelligence.routing;

import java.util.List;

/** Porta de percurso viário com geometria (ADR-0004), separada da matriz. */
public interface RoutingPort {

	/**
	 * @throws NoRouteException não existe caminho viário entre algum par consecutivo
	 * @throws RoutingUnavailableException motor fora do ar, tempo esgotado ou pedido recusado
	 * @throws IllegalArgumentException menos de 2 pontos ou acima do limite
	 */
	RoutePath route(List<Coordinate> waypoints);

}
