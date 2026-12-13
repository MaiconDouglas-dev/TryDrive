package br.dev.deliveryintelligence.identity.application;

/**
 * Resultado da renovação. Rejeição é um valor, não exceção, para que a revogação de família
 * (detecção de reuso) seja efetivada no commit em vez de desfeita por rollback.
 */
public sealed interface RefreshOutcome {

	record Renewed(TokenPair tokens) implements RefreshOutcome {
	}

	record Rejected() implements RefreshOutcome {
	}

}
