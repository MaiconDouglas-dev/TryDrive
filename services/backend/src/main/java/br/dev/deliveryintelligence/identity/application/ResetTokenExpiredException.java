package br.dev.deliveryintelligence.identity.application;

/** Link de recuperação expirado. */
public class ResetTokenExpiredException extends RuntimeException {

	public ResetTokenExpiredException() {
		super("Link de recuperação expirado");
	}

}
