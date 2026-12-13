package br.dev.deliveryintelligence.routes.domain;

import br.dev.deliveryintelligence.platform.ConflictException;

public class InvalidTransitionException extends ConflictException {

	public static final String CODE = "INVALID_TRANSITION";

	public InvalidTransitionException() {
		super(CODE);
	}

}
