package br.dev.deliveryintelligence.platform;

/** Regra de domínio violada por dado de entrada (400 {@code VALIDATION_FAILED}). Mensagem nunca contém o valor. */
public class InvalidInputException extends RuntimeException {

	private final String field;

	public InvalidInputException(String field, String reason) {
		super(reason);
		this.field = field;
	}

	public String field() {
		return field;
	}

	public static void check(boolean condition, String field, String reason) {
		if (!condition) {
			throw new InvalidInputException(field, reason);
		}
	}

}
