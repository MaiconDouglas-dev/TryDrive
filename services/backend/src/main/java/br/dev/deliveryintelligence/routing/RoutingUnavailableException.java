package br.dev.deliveryintelligence.routing;

/** O motor viário não respondeu ou recusou o pedido. {@code reason} é o código do provedor, sem dados do pedido. */
public class RoutingUnavailableException extends RuntimeException {

	private final String reason;

	public RoutingUnavailableException(String reason, Throwable cause) {
		super("Routing unavailable: " + reason, cause);
		this.reason = reason;
	}

	public String reason() {
		return reason;
	}

}
