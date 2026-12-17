package br.dev.deliveryintelligence.identity.application;

/** Operação sensível sem prova recente de posse da conta nesta sessão (403 REAUTHENTICATION_REQUIRED). */
public class ReauthenticationRequiredException extends RuntimeException {

	public ReauthenticationRequiredException() {
		super("Recent authentication required");
	}

}
