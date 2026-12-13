package br.dev.deliveryintelligence.identity.application;

/** Mesma resposta para e-mail inexistente, senha errada ou conta desativada (não revela qual). */
public class InvalidCredentialsException extends RuntimeException {

	public InvalidCredentialsException() {
		super("Invalid credentials");
	}

}
