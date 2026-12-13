package br.dev.deliveryintelligence.identity.infra;

import static org.assertj.core.api.Assertions.assertThat;

import java.time.Duration;
import java.time.Instant;

import org.junit.jupiter.api.Test;

import br.dev.deliveryintelligence.MutableClock;

class AttemptLimiterTest {

	private final MutableClock clock = new MutableClock(Instant.parse("2026-12-12T10:00:00Z"));

	private final AttemptLimiter limiter = new AttemptLimiter(3, Duration.ofMinutes(15), clock);

	@Test
	void blocksAfterLimitUntilWindowEnds() {
		for (int i = 0; i < 3; i++) {
			assertThat(limiter.blockedFor("k")).isEmpty();
			limiter.record("k");
		}
		assertThat(limiter.blockedFor("k")).contains(Duration.ofMinutes(15));

		clock.advance(Duration.ofMinutes(10));
		assertThat(limiter.blockedFor("k")).contains(Duration.ofMinutes(5));

		clock.advance(Duration.ofMinutes(5));
		assertThat(limiter.blockedFor("k")).isEmpty();
	}

	@Test
	void keysAreIndependentAndResettable() {
		for (int i = 0; i < 3; i++) {
			limiter.record("a");
		}
		assertThat(limiter.blockedFor("b")).isEmpty();
		limiter.reset("a");
		assertThat(limiter.blockedFor("a")).isEmpty();
	}

	@Test
	void retryAfterRoundsUpToAtLeastOneSecond() {
		assertThat(RetryAfter.seconds(Duration.ofMillis(1))).isEqualTo(1);
		assertThat(RetryAfter.seconds(Duration.ofMillis(1500))).isEqualTo(2);
		assertThat(RetryAfter.seconds(Duration.ZERO)).isEqualTo(1);
	}

}
