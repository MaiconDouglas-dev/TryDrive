package br.dev.deliveryintelligence.addresses.domain;

/** Resolução geográfica de uma linha importada (CTO REVIEW 005, Missão 2). */
public enum GeoStatus {

	/** Aguardando o geocodificador (ou nova tentativa depois de base indisponível). */
	PENDING,
	/** Reivindicada por um worker. */
	PROCESSING,
	/** Localizada: pelo geocodificador (confiável), por candidato escolhido ou pela memória do usuário. */
	LOCATED,
	/** Há candidato, mas com baixa confiança ou sinal de risco: o usuário confirma. */
	NEEDS_REVIEW,
	/** Candidatos parecidos em lugares diferentes: o usuário escolhe. */
	AMBIGUOUS,
	NOT_FOUND,
	/** Fora da base geográfica carregada. */
	OUT_OF_COVERAGE,
	/**
	 * O geocodificador ficou indisponível em todas as tentativas (CTO REVIEW 006, Missão 2). Estado final até o
	 * usuário pedir nova tentativa, corrigir o endereço ou colocar o pino.
	 */
	FAILED,
	/** Pino colocado à mão pelo usuário (validado: cobertura e acesso viário). */
	MANUAL,
	/** Linha ignorada na revisão. */
	IGNORED;

	/** Tem ponto utilizável para virar parada. */
	public boolean resolved() {
		return this == LOCATED || this == MANUAL;
	}

}
