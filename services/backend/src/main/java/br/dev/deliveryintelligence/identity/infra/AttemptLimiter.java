package br.dev.deliveryintelligence.identity.infra;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.Iterator;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Optional;

/**
 * Contador de janela fixa em memória, para uma instância (CTO REVIEW 002, item 5):
 * <ul>
 * <li><b>Atômico:</b> {@link #tryAcquire} consulta e registra sob a mesma trava — N chamadas simultâneas nunca passam
 * do limite.</li>
 * <li><b>Memória limitada:</b> no máximo {@code maxKeys} chaves. Ao lotar, remove primeiro as janelas vencidas e,
 * se ainda faltar espaço, a janela mais antiga. Trade-off documentado: sob inundação de chaves novas, um bloqueio
 * antigo pode ser esquecido antes do prazo — preferível a esgotar a memória do servidor.</li>
 * </ul>
 * Chaves devem chegar pseudonimizadas (hash), nunca e-mail ou IP em claro.
 */
public class AttemptLimiter {

	private record Window(Instant start, int count) {
	}

	private final int maxAttempts;

	private final Duration window;

	private final int maxKeys;

	private final Clock clock;

	/** Ordem de inserção = ordem de início da janela (janelas renovadas são reinseridas no fim). */
	private final LinkedHashMap<String, Window> windows = new LinkedHashMap<>();

	public AttemptLimiter(int maxAttempts, Duration window, int maxKeys, Clock clock) {
		if (maxAttempts < 1 || window.isNegative() || window.isZero() || maxKeys < 1) {
			throw new IllegalArgumentException("Limite inválido");
		}
		this.maxAttempts = maxAttempts;
		this.window = window;
		this.maxKeys = maxKeys;
		this.clock = clock;
	}

	/**
	 * Registra uma tentativa se ainda houver cota. Devolve vazio se a tentativa foi permitida, ou o tempo restante de
	 * bloqueio (nada é registrado nesse caso).
	 */
	public synchronized Optional<Duration> tryAcquire(String key) {
		Instant now = clock.instant();
		Window current = windows.get(key);
		if (current == null || isExpired(current, now)) {
			if (current != null) {
				windows.remove(key);
			}
			makeRoom(now);
			windows.put(key, new Window(now, 1));
			return Optional.empty();
		}
		if (current.count() >= maxAttempts) {
			return Optional.of(Duration.between(now, current.start().plus(window)));
		}
		windows.put(key, new Window(current.start(), current.count() + 1));
		return Optional.empty();
	}

	/** Só consulta, sem registrar. */
	public synchronized Optional<Duration> blockedFor(String key) {
		Instant now = clock.instant();
		Window current = windows.get(key);
		if (current == null || isExpired(current, now) || current.count() < maxAttempts) {
			return Optional.empty();
		}
		return Optional.of(Duration.between(now, current.start().plus(window)));
	}

	public synchronized void reset(String key) {
		windows.remove(key);
	}

	synchronized int trackedKeys() {
		return windows.size();
	}

	private void makeRoom(Instant now) {
		if (windows.size() < maxKeys) {
			return;
		}
		windows.values().removeIf(w -> isExpired(w, now));
		Iterator<Map.Entry<String, Window>> oldest = windows.entrySet().iterator();
		while (windows.size() >= maxKeys && oldest.hasNext()) {
			oldest.next();
			oldest.remove();
		}
	}

	private boolean isExpired(Window w, Instant now) {
		return !now.isBefore(w.start().plus(window));
	}

}
