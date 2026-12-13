package br.dev.deliveryintelligence.identity.domain;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.NullAndEmptySource;
import org.junit.jupiter.params.provider.ValueSource;
import org.junit.jupiter.api.Test;

class EmailAddressTest {

	@Test
	void normalizesCaseAndSurroundingSpaces() {
		assertThat(EmailAddress.parse("  Carlos.Entregas@Example.COM ").value()).isEqualTo("carlos.entregas@example.com");
	}

	@ParameterizedTest
	@NullAndEmptySource
	@ValueSource(strings = { "sem-arroba", "a@b", "a b@c.com", "@example.com", "a@@example.com" })
	void rejectsMalformed(String raw) {
		assertThatThrownBy(() -> EmailAddress.parse(raw)).isInstanceOf(InvalidEmailException.class);
	}

	@Test
	void rejectsTooLong() {
		String local = "a".repeat(250);
		assertThatThrownBy(() -> EmailAddress.parse(local + "@x.com")).isInstanceOf(InvalidEmailException.class);
	}

	@Test
	void neverPrintsValue() {
		assertThat(EmailAddress.parse("pii@example.com").toString()).doesNotContain("pii");
	}

}
