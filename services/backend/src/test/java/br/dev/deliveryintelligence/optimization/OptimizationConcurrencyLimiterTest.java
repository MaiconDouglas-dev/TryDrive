package br.dev.deliveryintelligence.optimization;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.atomic.AtomicInteger;

import org.junit.jupiter.api.Test;

class OptimizationConcurrencyLimiterTest {

	@Test
	void onePerUserAndAGlobalCeiling() {
		var limiter = new OptimizationConcurrencyLimiter(2);
		var a = limiter.tryAcquire("ana");
		assertThat(a).isPresent();
		assertThat(limiter.tryAcquire("ana")).isEmpty(); // mesma pessoa não roda duas
		var b = limiter.tryAcquire("bia");
		assertThat(b).isPresent();
		assertThat(limiter.tryAcquire("caio")).isEmpty(); // teto global
		a.get().close();
		a.get().close(); // idempotente
		assertThat(limiter.available()).isEqualTo(1);
		assertThat(limiter.tryAcquire("caio")).isPresent();
		assertThat(limiter.tryAcquire("ana")).isEmpty(); // teto de novo, mesmo liberada
	}

	@Test
	void neverExceedsTheCeilingUnderContention() throws Exception {
		var limiter = new OptimizationConcurrencyLimiter(3);
		AtomicInteger running = new AtomicInteger();
		AtomicInteger maxSeen = new AtomicInteger();
		AtomicInteger granted = new AtomicInteger();
		CountDownLatch start = new CountDownLatch(1);
		List<java.util.concurrent.Future<?>> futures = new ArrayList<>();
		try (ExecutorService pool = Executors.newFixedThreadPool(16)) {
			for (int t = 0; t < 16; t++) {
				int user = t % 8; // usuários repetidos competindo
				futures.add(pool.submit(() -> {
					start.await();
					for (int i = 0; i < 2000; i++) {
						var permit = limiter.tryAcquire(user);
						if (permit.isPresent()) {
							granted.incrementAndGet();
							maxSeen.accumulateAndGet(running.incrementAndGet(), Math::max);
							running.decrementAndGet();
							permit.get().close();
						}
					}
					return null;
				}));
			}
			start.countDown();
			for (var f : futures) {
				f.get();
			}
		}
		assertThat(maxSeen.get()).isLessThanOrEqualTo(3);
		assertThat(granted.get()).isPositive();
		assertThat(limiter.available()).isEqualTo(3); // nenhuma vaga perdida
	}

}
