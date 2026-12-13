package br.dev.deliveryintelligence.users.domain;

import br.dev.deliveryintelligence.platform.InvalidInputException;

final class Text {

	private Text() {
	}

	/** Texto livre opcional: apara espaços, vazio vira null, sem caracteres de controle, com limite de tamanho. */
	static String optional(String raw, int maxLength, String field) {
		if (raw == null || raw.isBlank()) {
			return null;
		}
		String value = raw.strip();
		InvalidInputException.check(value.codePoints().noneMatch(Character::isISOControl), field, "Caracteres inválidos.");
		InvalidInputException.check(value.length() <= maxLength, field, "Máximo de " + maxLength + " caracteres.");
		return value;
	}

}
