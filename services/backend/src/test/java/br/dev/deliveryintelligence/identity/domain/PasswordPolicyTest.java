package br.dev.deliveryintelligence.identity.domain;

import static org.assertj.core.api.Assertions.assertThatCode;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import org.junit.jupiter.api.Test;

class PasswordPolicyTest {

	private final EmailAddress email = EmailAddress.parse("carlos@example.com");

	@Test
	void acceptsLongEnoughUncommonPassword() {
		assertThatCode(() -> PasswordPolicy.validate("rota-do-dia-42", email)).doesNotThrowAnyException();
	}

	@Test
	void acceptsUnicodeCountingCodePoints() {
		assertThatCode(() -> PasswordPolicy.validate("çãéíõú🚚🚚", email)).doesNotThrowAnyException();
	}

	@Test
	void rejectsShort() {
		assertViolation("curta1", PasswordPolicy.Violation.TOO_SHORT);
	}

	@Test
	void rejectsTooLong() {
		assertViolation("x".repeat(129), PasswordPolicy.Violation.TOO_LONG);
	}

	@Test
	void rejectsCommonIgnoringCase() {
		assertViolation("PassWord1", PasswordPolicy.Violation.TOO_COMMON);
	}

	@Test
	void rejectsEmailOrItsLocalPart() {
		assertViolation("Carlos@Example.com", PasswordPolicy.Violation.SAME_AS_EMAIL);
		EmailAddress longLocal = EmailAddress.parse("entregador@example.com");
		assertThatThrownBy(() -> PasswordPolicy.validate("Entregador", longLocal))
			.isInstanceOfSatisfying(WeakPasswordException.class, ex -> org.assertj.core.api.Assertions
				.assertThat(ex.violation()).isEqualTo(PasswordPolicy.Violation.SAME_AS_EMAIL));
	}

	private void assertViolation(String password, PasswordPolicy.Violation expected) {
		assertThatThrownBy(() -> PasswordPolicy.validate(password, email))
			.isInstanceOfSatisfying(WeakPasswordException.class, ex -> org.assertj.core.api.Assertions
				.assertThat(ex.violation()).isEqualTo(expected));
	}

}
