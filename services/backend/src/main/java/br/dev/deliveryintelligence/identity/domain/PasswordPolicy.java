package br.dev.deliveryintelligence.identity.domain;

import java.util.Locale;
import java.util.Set;

/**
 * Política de senha alinhada ao NIST SP 800-63B: comprimento mínimo, sem regras de composição,
 * rejeitando senhas óbvias. Uma checagem contra listas de senhas vazadas fica para evolução futura.
 */
public final class PasswordPolicy {

	public static final int MIN_LENGTH = 8;

	public static final int MAX_LENGTH = 128;

	public enum Violation { TOO_SHORT, TOO_LONG, TOO_COMMON, SAME_AS_EMAIL }

	private static final Set<String> COMMON = Set.of("12345678", "123456789", "1234567890", "password",
			"password1", "senha123", "senha1234", "qwerty123", "11111111", "00000000", "abcd1234", "iloveyou");

	private PasswordPolicy() {
	}

	public static void validate(String password, EmailAddress email) {
		if (password == null || password.codePointCount(0, password.length()) < MIN_LENGTH) {
			throw new WeakPasswordException(Violation.TOO_SHORT);
		}
		if (password.codePointCount(0, password.length()) > MAX_LENGTH) {
			throw new WeakPasswordException(Violation.TOO_LONG);
		}
		String lower = password.toLowerCase(Locale.ROOT);
		if (COMMON.contains(lower)) {
			throw new WeakPasswordException(Violation.TOO_COMMON);
		}
		if (lower.equals(email.value()) || lower.equals(email.value().substring(0, email.value().indexOf('@')))) {
			throw new WeakPasswordException(Violation.SAME_AS_EMAIL);
		}
	}

}
