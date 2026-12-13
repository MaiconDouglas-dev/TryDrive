package br.dev.deliveryintelligence.identity.infra;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.Optional;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Contador de janela fixa em memória. Suficiente para uma instância; não é distribuído.
 * Chaves devem ser pseudonimizadas pelo chamador (sem e-mail/IP em claro quando evitável).
 */
public class AttemptLimiter {

	private static final int EVICTION_THRESHOLD = 50_000;

	private record Window(Instant start, int count) {
	}

	private final int maxAttempts;

	private final Duration window;

	private final Clock clock;

	private final ConcurrentHashMap<String, Window> windows = new ConcurrentHashMap<>();

	public AttemptLimiter(int maxAttempts, Duration window, Clock clock) {
		if (maxAttempts < 1 || window.isNegative() || window.isZero()) {
			throw new IllegalArgumentException("Limite inválido");
		}
		this.maxAttempts = maxAttempts;
		this.window = window;
		this.clock = clock;
	}

	/** Tempo restante de bloqueio, se a chave atingiu o limite na janela atual. */
	public Optional<Duration> blockedFor(String key) {
		Instant now = clock.instant();
		Window current = windows.get(key);
		if (current == null || isExpired(current, now) || current.count() < maxAttempts) {
			return Optional.empty();
		}
		return Optional.of(Duration.between(now, current.start().plus(window)));
	}

	public void record(String key) {
		Instant now = clock.instant();
		windows.compute(key, (k, w) -> (w == null || isExpired(w, now)) ? new Window(now, 1)
				: new Window(w.start(), w.count() + 1));
		if (windows.size() > EVICTION_THRESHOLD) {
			windows.entrySet().removeIf(entry -> isExpired(entry.getValue(), now));
		}
	}

	public void reset(String key) {
		windows.remove(key);
	}

	private boolean isExpired(Window w, Instant now) {
		return !now.isBefore(w.start().plus(window));
	}

}
