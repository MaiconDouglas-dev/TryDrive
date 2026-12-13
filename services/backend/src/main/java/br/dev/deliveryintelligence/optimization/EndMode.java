package br.dev.deliveryintelligence.optimization;

public enum EndMode {

	/** Termina no ponto de partida (índice 0 da matriz). */
	RETURN_TO_START,
	/** Termina num ponto fixo (último índice da matriz). */
	FIXED_END,
	/** Termina na última parada. */
	OPEN

}
