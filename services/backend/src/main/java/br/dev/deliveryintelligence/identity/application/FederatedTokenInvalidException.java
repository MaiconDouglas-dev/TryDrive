package br.dev.deliveryintelligence.identity.application;

/** Token do provedor inválido. */
public class FederatedTokenInvalidException extends RuntimeException {

	public FederatedTokenInvalidException() {
		super("Token do provedor inválido");
	}

}
