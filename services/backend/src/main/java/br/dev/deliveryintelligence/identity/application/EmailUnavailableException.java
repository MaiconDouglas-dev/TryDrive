package br.dev.deliveryintelligence.identity.application;

public class EmailUnavailableException extends RuntimeException {

	public EmailUnavailableException() {
		super("E-mail unavailable");
	}

}
