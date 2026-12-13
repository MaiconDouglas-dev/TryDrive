package br.dev.deliveryintelligence.identity.domain;

public class WeakPasswordException extends RuntimeException {

	private final PasswordPolicy.Violation violation;

	public WeakPasswordException(PasswordPolicy.Violation violation) {
		super("Password rejected: " + violation);
		this.violation = violation;
	}

	public PasswordPolicy.Violation violation() {
		return violation;
	}

}
