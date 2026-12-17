package br.dev.deliveryintelligence.identity.application;

/** Login com este provedor indisponível. */
public class FederatedProviderUnavailableException extends RuntimeException {

	public FederatedProviderUnavailableException() {
		super("Login com este provedor indisponível");
	}

}
