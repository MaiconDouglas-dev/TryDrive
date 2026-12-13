package br.dev.deliveryintelligence.identity.domain;

import java.util.Locale;
import java.util.regex.Pattern;

/** E-mail normalizado (sem espaços nas pontas, minúsculas). Validação propositalmente simples. */
public record EmailAddress(String value) {

	public static final int MAX_LENGTH = 254;

	private static final Pattern SHAPE = Pattern.compile("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$");

	public EmailAddress {
		if (value == null || value.length() > MAX_LENGTH || !SHAPE.matcher(value).matches()
				|| !value.equals(value.strip().toLowerCase(Locale.ROOT))) {
			throw new InvalidEmailException();
		}
	}

	public static EmailAddress parse(String raw) {
		if (raw == null) {
			throw new InvalidEmailException();
		}
		return new EmailAddress(raw.strip().toLowerCase(Locale.ROOT));
	}

	@Override
	public String toString() {
		return "EmailAddress[***]"; // nunca vazar PII em logs
	}

}
