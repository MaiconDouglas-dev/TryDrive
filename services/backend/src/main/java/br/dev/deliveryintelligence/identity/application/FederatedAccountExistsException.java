package br.dev.deliveryintelligence.identity.application;

/** Já existe conta com este e-mail. */
public class FederatedAccountExistsException extends RuntimeException {

	public FederatedAccountExistsException() {
		super("Já existe conta com este e-mail");
	}

}
