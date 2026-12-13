package br.dev.deliveryintelligence.identity.infra;

import java.time.Duration;

public final class RetryAfter {

	private RetryAfter() {
	}

	/** Segundos inteiros, arredondados para cima, nunca menor que 1. */
	public static long seconds(Duration remaining) {
		long seconds = (remaining.toMillis() + 999) / 1000;
		return Math.max(1, seconds);
	}

}
