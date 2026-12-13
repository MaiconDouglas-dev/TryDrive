package br.dev.deliveryintelligence.identity.infra;

import static org.assertj.core.api.Assertions.assertThat;

import java.time.Duration;
import java.time.Instant;

import org.junit.jupiter.api.Test;

import br.dev.deliveryintelligence.MutableClock;

class AttemptLimiterTest {

	private final MutableClock clock = new MutableClock(Instant.parse("2026-12-12T10:00:00Z"));

	private final AttemptLimiter limiter = new AttemptLimiter(3, Duration.ofMinutes(15), 1000, clock);

	@Test
	void blocksAfterLimitUntilWindowEnds() {
		for (int i = 0; i < 3; i++) {
			assertThat(limiter.tryAcquire("k")).isEmpty();
		}
		assertThat(limiter.tryAcquire("k")).contains(Duration.ofMinutes(15));
		assertThat(limiter.blockedFor("k")).contains(Duration.ofMinutes(15));

		clock.advance(Duration.ofMinutes(10));
		assertThat(limiter.tryAcquire("k")).contains(Duration.ofMinutes(5));

		clock.advance(Duration.ofMinutes(5));
		assertThat(limiter.tryAcquire("k")).isEmpty();
	}

	@Test
	void blockedAttemptsAreNotCounted() {
		for (int i = 0; i < 3; i++) {
			limiter.tryAcquire("k");
		}
		for (int i = 0; i < 10; i++) {
			limiter.tryAcquire("k"); // bloqueadas: não estendem a janela
		}
		clock.advance(Duration.ofMinutes(15));
		assertThat(limiter.tryAcquire("k")).isEmpty();
	}

	@Test
	void keysAreIndependentAndResettable() {
		for (int i = 0; i < 3; i++) {
			limiter.tryAcquire("a");
		}
		assertThat(limiter.blockedFor("b")).isEmpty();
		limiter.reset("a");
		assertThat(limiter.tryAcquire("a")).isEmpty();
	}

	@Test
	void retryAfterRoundsUpToAtLeastOneSecond() {
		assertThat(RetryAfter.seconds(Duration.ofMillis(1))).isEqualTo(1);
		assertThat(RetryAfter.seconds(Duration.ofMillis(1500))).isEqualTo(2);
		assertThat(RetryAfter.seconds(Duration.ZERO)).isEqualTo(1);
	}

	/** Item 5: memória limitada mesmo sob inundação de chaves novas. */
	@Test
	void trackedKeysNeverExceedTheCap() {
		AttemptLimiter small = new AttemptLimiter(3, Duration.ofMinutes(15), 100, clock);
		for (int i = 0; i < 10_000; i++) {
			small.tryAcquire("flood-" + i);
			assertThat(small.trackedKeys()).isLessThanOrEqualTo(100);
		}
	}

	@Test
	void whenFullExpiredWindowsGoFirstThenTheOldest() {
		AttemptLimiter small = new AttemptLimiter(1, Duration.ofMinutes(15), 3, clock);
		small.tryAcquire("old");
		clock.advance(Duration.ofMinutes(16)); // "old" venceu
		small.tryAcquire("a");
		small.tryAcquire("b");
		small.tryAcquire("c"); // lotado: sai a vencida, "a" fica
		assertThat(small.blockedFor("a")).isPresent();
		small.tryAcquire("d"); // lotado sem vencidas: sai a mais antiga ("a")
		assertThat(small.blockedFor("a")).isEmpty();
		assertThat(small.blockedFor("d")).isPresent();
	}

}
