package br.dev.deliveryintelligence.identity.application;

/** Provedor não informou e-mail verificado. */
public class FederatedEmailRequiredException extends RuntimeException {

	public FederatedEmailRequiredException() {
		super("Provedor não informou e-mail verificado");
	}

}
