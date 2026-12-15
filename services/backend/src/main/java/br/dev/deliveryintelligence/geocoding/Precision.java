package br.dev.deliveryintelligence.geocoding;

/**
 * Até onde o ponto é confiável. Só {@link #ROOFTOP} e {@link #ROOFTOP_ESTIMATED} representam o imóvel; os outros NUNCA
 * podem ser tratados como localização precisa (CTO REVIEW 004).
 */
public enum Precision {

	/** Coordenada do próprio número (CNEFE níveis 1–2). */
	ROOFTOP,
	/** Coordenada do número, estimada pelo IBGE (nível 3). */
	ROOFTOP_ESTIMATED,
	/** Número não encontrado: ponto de um número vizinho, ou face de quadra (nível 4). */
	STREET_SEGMENT,
	/** Sem número: ponto representativo do logradouro (pode estar longe da porta). */
	STREET,
	/** Localidade ou setor censitário (níveis 5–6). */
	LOCALITY;

	public boolean isBuilding() {
		return this == ROOFTOP || this == ROOFTOP_ESTIMATED;
	}

}
