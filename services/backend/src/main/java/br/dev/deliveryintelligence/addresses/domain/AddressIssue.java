package br.dev.deliveryintelligence.addresses.domain;

/**
 * Problemas detectados numa linha (RF-04.5). {@link Severity#ERROR} exige revisão ou aceite explícito antes de
 * virar parada; {@link Severity#WARNING} é informativo.
 */
public enum AddressIssue {

	MISSING_STREET(Severity.ERROR),
	MISSING_NUMBER(Severity.ERROR),
	/** "S/N": comum e válido, mas dificulta achar o ponto. */
	NO_NUMBER(Severity.WARNING),
	INVALID_CEP(Severity.ERROR),
	/** CEP fora da faixa da UF informada. */
	CEP_STATE_MISMATCH(Severity.ERROR),
	/** Sem CEP e sem cidade: impossível localizar. */
	MISSING_LOCALITY(Severity.ERROR),
	/** Tem cidade mas não CEP: localizável, com menos precisão. */
	MISSING_CEP(Severity.WARNING),
	/** Mesmo id de encomenda em mais de uma linha: provável colagem repetida. */
	DUPLICATE_PARCEL(Severity.ERROR),
	/** Mesmo endereço e complemento, sem id de encomenda: pode ser repetição ou duas encomendas. */
	POSSIBLE_DUPLICATE(Severity.WARNING),
	/** Parte do texto não foi classificada, ou a rua não começa com um tipo conhecido. */
	LOW_CONFIDENCE(Severity.WARNING),
	LINE_TOO_LONG(Severity.ERROR);

	public enum Severity {

		ERROR, WARNING

	}

	private final Severity severity;

	AddressIssue(Severity severity) {
		this.severity = severity;
	}

	public Severity severity() {
		return severity;
	}

}
