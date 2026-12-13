package br.dev.deliveryintelligence.identity.infra;

import static org.assertj.core.api.Assertions.assertThat;

import java.time.Clock;
import java.time.Duration;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;

import org.junit.jupiter.api.RepeatedTest;

/**
 * Item 5 (CTO REVIEW 002). Antes da correção, o padrão "consultar e depois registrar" deixou passar 64 de 64
 * tentativas simultâneas com limite 5 (log em target/cto-review-002-before.log). {@code tryAcquire} é atômico.
 */
class AttemptLimiterRaceTest {

	@RepeatedTest(20)
	void concurrentAttemptsNeverExceedTheLimit() throws Exception {
		AttemptLimiter limiter = new AttemptLimiter(5, Duration.ofMinutes(1), 1000, Clock.systemUTC());
		AtomicInteger allowed = new AtomicInteger();
		int threads = 64;
		CountDownLatch start = new CountDownLatch(1);
		var pool = Executors.newFixedThreadPool(threads);
		for (int i = 0; i < threads; i++) {
			pool.submit(() -> {
				start.await();
				if (limiter.tryAcquire("k").isEmpty()) {
					allowed.incrementAndGet();
				}
				return null;
			});
		}
		start.countDown();
		pool.shutdown();
		assertThat(pool.awaitTermination(10, TimeUnit.SECONDS)).isTrue();
		assertThat(allowed.get()).as("tentativas que passaram com limite 5").isEqualTo(5);
	}

}
