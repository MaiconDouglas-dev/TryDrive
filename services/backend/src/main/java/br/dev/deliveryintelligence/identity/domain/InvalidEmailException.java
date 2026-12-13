package br.dev.deliveryintelligence.identity.domain;

public class InvalidEmailException extends RuntimeException {

	public InvalidEmailException() {
		super("Invalid e-mail address");
	}

}
