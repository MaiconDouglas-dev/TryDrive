package br.dev.deliveryintelligence.optimization;

import java.util.Optional;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.Semaphore;

/**
 * Limite de otimizações simultâneas para a futura API (CTO REVIEW 004, Missão 3). Medição: cada resolução ocupa ~1
 * núcleo durante todo o limite de tempo (8 em paralelo = 16 s de CPU em 2 s) e soma ~35 MB no pior caso (200 paradas).
 * Portanto: um teto global por instância (padrão: núcleos − 1, mínimo 1) e no máximo UMA otimização por usuário.
 * Não enfileira: quem não consegue vaga recebe recusa imediata (a API devolverá 429/"tente de novo"), sem prender
 * threads esperando.
 */
public final class OptimizationConcurrencyLimiter {

	private final Semaphore global;

	private final Set<Object> busyUsers = ConcurrentHashMap.newKeySet();

	public OptimizationConcurrencyLimiter(int maxConcurrent) {
		if (maxConcurrent < 1) {
			throw new IllegalArgumentException("maxConcurrent deve ser >= 1");
		}
		this.global = new Semaphore(maxConcurrent);
	}

	public static OptimizationConcurrencyLimiter forThisMachine() {
		return new OptimizationConcurrencyLimiter(Math.max(1, Runtime.getRuntime().availableProcessors() - 1));
	}

	/** Vaga para o usuário, ou vazio se ele já tem uma otimização rodando ou a instância está no teto. */
	public Optional<Permit> tryAcquire(Object userId) {
		if (!busyUsers.add(userId)) {
			return Optional.empty();
		}
		if (!global.tryAcquire()) {
			busyUsers.remove(userId);
			return Optional.empty();
		}
		return Optional.of(new Permit(userId));
	}

	public int available() {
		return global.availablePermits();
	}

	/** Devolve a vaga ao fechar (use em try-with-resources). Fechar duas vezes não devolve duas vagas. */
	public final class Permit implements AutoCloseable {

		private final Object userId;

		private boolean closed;

		private Permit(Object userId) {
			this.userId = userId;
		}

		@Override
		public synchronized void close() {
			if (!closed) {
				closed = true;
				busyUsers.remove(userId);
				global.release();
			}
		}

	}

}
