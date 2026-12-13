package br.dev.deliveryintelligence.routing;

/** Não há caminho viário (ex.: ilha sem ligação, via isolada). Não é falha do motor e nunca vira linha reta. */
public class NoRouteException extends RuntimeException {

	public NoRouteException() {
		super("No road route between the given points");
	}

}
