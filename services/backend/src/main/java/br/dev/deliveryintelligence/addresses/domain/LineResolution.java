package br.dev.deliveryintelligence.addresses.domain;

/** Decisão do usuário sobre uma linha importada. */
public enum LineResolution {

	/** Ainda não revisada. */
	PENDING,
	/** Problemas conhecidos e aceitos como estão (ex.: S/N real). */
	ACCEPTED,
	/** Campos corrigidos pelo usuário; problemas recalculados. */
	FIXED,
	/** Fora da rota. A linha continua guardada, nunca é apagada silenciosamente. */
	IGNORED

}
