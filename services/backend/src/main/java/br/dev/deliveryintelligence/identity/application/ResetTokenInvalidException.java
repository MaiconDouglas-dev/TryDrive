package br.dev.deliveryintelligence.identity.application;

/** Link de recuperação inválido ou já usado. */
public class ResetTokenInvalidException extends RuntimeException {

	public ResetTokenInvalidException() {
		super("Link de recuperação inválido ou já usado");
	}

}
