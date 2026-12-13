package br.dev.deliveryintelligence.platform;

import static org.assertj.core.api.Assertions.assertThat;

import java.time.Instant;
import java.util.UUID;

import org.junit.jupiter.api.Test;

class Uuid7Test {

	@Test
	void hasVersion7AndRfcVariant() {
		UUID id = Uuid7.next(Instant.now());
		assertThat(id.version()).isEqualTo(7);
		assertThat(id.variant()).isEqualTo(2);
	}

	@Test
	void encodesTimestampInMostSignificantBits() {
		Instant t = Instant.parse("2026-12-12T12:00:00.123Z");
		assertThat(Uuid7.next(t).getMostSignificantBits() >>> 16).isEqualTo(t.toEpochMilli());
	}

	@Test
	void isOrderedByTimeAndUnique() {
		UUID earlier = Uuid7.next(Instant.parse("2026-01-01T00:00:00Z"));
		UUID later = Uuid7.next(Instant.parse("2026-01-01T00:00:00.001Z"));
		assertThat(earlier.toString()).isLessThan(later.toString());
		assertThat(Uuid7.next(Instant.EPOCH)).isNotEqualTo(Uuid7.next(Instant.EPOCH));
	}

}
