package br.dev.deliveryintelligence.addresses.domain;

/**
 * Problemas detectados numa linha (RF-04.5), classificados pelo que o usuário pode fazer (CTO REVIEW 002, item 1):
 * <ul>
 * <li>{@link Severity#WARNING}: informa; não bloqueia.</li>
 * <li>{@link Severity#CORRECTABLE}: bloqueia até corrigir ({@code FIXED}) ou aceitar ({@code ACCEPTED}) como está.</li>
 * <li>{@link Severity#BLOCKING}: só corrigindo ou ignorando; aceitar é recusado.</li>
 * <li>{@link Severity#NEEDS_LOCATION}: impossível localizar; corrigir com localidade ou ignorar. Quando houver
 * correção manual de coordenadas (ciclo 2.4/Fase 3), poderá ser resolvido com um ponto no mapa.</li>
 * </ul>
 */
public enum AddressIssue {

	MISSING_STREET(Severity.BLOCKING),
	/** Pode existir de fato (lote sem número) — o usuário decide. */
	MISSING_NUMBER(Severity.CORRECTABLE),
	/** "S/N": comum e válido, mas dificulta achar o ponto. */
	NO_NUMBER(Severity.WARNING),
	/** O CEP informado é descartado; a localização segue por cidade/UF. */
	INVALID_CEP(Severity.CORRECTABLE),
	/** CEP fora da faixa da UF: um dos dois está errado. */
	CEP_STATE_MISMATCH(Severity.CORRECTABLE),
	/** Sem CEP válido e sem cidade: impossível localizar. */
	MISSING_LOCALITY(Severity.NEEDS_LOCATION),
	/** Tem cidade mas não CEP: localizável, com menos precisão. */
	MISSING_CEP(Severity.WARNING),
	/** Mesmo id de encomenda em mais de uma linha: uma precisa ser corrigida ou ignorada. */
	DUPLICATE_PARCEL(Severity.BLOCKING),
	/** Mesmo endereço e complemento, sem id de encomenda: pode ser repetição ou duas encomendas. */
	POSSIBLE_DUPLICATE(Severity.WARNING),
	/** Parte do texto não foi classificada, ou a rua não começa com um tipo conhecido. */
	LOW_CONFIDENCE(Severity.WARNING),
	/** Linha acima de 300 caracteres: guardada truncada e não analisada; precisa ser corrigida. */
	LINE_TOO_LONG(Severity.BLOCKING);

	public enum Severity {

		WARNING, CORRECTABLE, BLOCKING, NEEDS_LOCATION;

		/** Pode ser liberado com {@code ACCEPTED}. */
		public boolean acceptable() {
			return this == WARNING || this == CORRECTABLE;
		}

	}

	private final Severity severity;

	AddressIssue(Severity severity) {
		this.severity = severity;
	}

	public Severity severity() {
		return severity;
	}

}
