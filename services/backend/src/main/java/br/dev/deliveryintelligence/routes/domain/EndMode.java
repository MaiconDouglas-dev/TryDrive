package br.dev.deliveryintelligence.routes.domain;

public enum EndMode {

	/** Volta ao ponto de partida. */
	RETURN_TO_START,
	/** Termina num ponto definido. */
	FIXED_END,
	/** Termina na última parada. */
	OPEN

}
