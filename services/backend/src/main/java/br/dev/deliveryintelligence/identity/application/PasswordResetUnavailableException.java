package br.dev.deliveryintelligence.identity.application;

/** Recuperação de senha indisponível. */
public class PasswordResetUnavailableException extends RuntimeException {

	public PasswordResetUnavailableException() {
		super("Recuperação de senha indisponível");
	}

}
