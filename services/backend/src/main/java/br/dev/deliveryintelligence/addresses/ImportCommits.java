package br.dev.deliveryintelligence.addresses;

import java.util.List;
import java.util.UUID;

/**
 * API pública do módulo: entregar um lote revisado para virar paradas de uma rota. Participa da transação de quem
 * chama — se a criação das paradas falhar, o lote não fica marcado.
 */
public interface ImportCommits {

	String IMPORT_NOT_READY = "IMPORT_NOT_READY";

	String IMPORT_ALREADY_COMMITTED = "IMPORT_ALREADY_COMMITTED";

	/** A chave gravada no lote foi enviada com outra intenção (rota, versão ou política). */
	String IDEMPOTENCY_KEY_REUSED = "IDEMPOTENCY_KEY_REUSED";

	/** O que fazer com encomenda que já está na rota. */
	enum DuplicatePolicy {

		REJECT, SKIP

	}

	/**
	 * Intenção de confirmar (ADR-0011): a rota pedida, a versão do lote que a pessoa revisou, a política efetiva e a
	 * chave da tentativa. A versão é a proteção; a chave só identifica a tentativa.
	 */
	record CommitIntent(UUID routeId, long reviewedVersion, DuplicatePolicy policy, String key) {
	}

	/**
	 * Marca o lote como usado pela rota, guarda a tentativa e devolve as linhas não ignoradas, na ordem original.
	 * @throws br.dev.deliveryintelligence.platform.NotFoundException lote inexistente ou de outro usuário
	 * @throws br.dev.deliveryintelligence.platform.ConflictException {@link #IDEMPOTENCY_KEY_REUSED},
	 * {@link #IMPORT_ALREADY_COMMITTED}, {@code VERSION_CONFLICT} (o lote não está na versão revisada) ou
	 * {@link #IMPORT_NOT_READY}, nesta ordem
	 */
	List<CommittedLine> commit(UUID userId, UUID batchId, CommitIntent intent);

	/**
	 * {@code stopKey} nulo = a linha vira uma parada sozinha. {@code lat/lng} nulos só quando a localização não é exigida
	 * ({@code di.imports.location.required=false}). {@code groupBasis}: por que a linha está junto de outras
	 * ({@code SINGLE}, {@code GEO_CONFIRMED}, {@code USER_CONFIRMED} ou {@code TEXTUAL_KEY}).
	 */
	record CommittedLine(int lineNo, String stopKey, String street, String number, String complement, String district,
			String city, String state, String postalCode, String parcelId, java.math.BigDecimal lat,
			java.math.BigDecimal lng, String geoPrecision, String geoSource, String entrance, String groupBasis) {

		@Override
		public String toString() {
			return "CommittedLine[" + lineNo + "]";
		}
	}

}
