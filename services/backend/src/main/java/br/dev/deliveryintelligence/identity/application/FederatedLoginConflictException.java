package br.dev.deliveryintelligence.identity.application;

/** Login simultâneo da mesma conta. */
public class FederatedLoginConflictException extends RuntimeException {

	public FederatedLoginConflictException() {
		super("Login simultâneo da mesma conta");
	}

}
