package br.dev.deliveryintelligence.platform;

/** Formato do cabeçalho {@code Idempotency-Key} quando ele é obrigatório. */
public final class IdempotencyKeys {

	private IdempotencyKeys() {
	}

	public static String require(String key) {
		InvalidInputException.check(key != null && key.matches("[A-Za-z0-9_.:-]{8,100}"), "Idempotency-Key",
				"Obrigatório: de 8 a 100 caracteres, letras, números, _ . : -");
		return key;
	}

}
