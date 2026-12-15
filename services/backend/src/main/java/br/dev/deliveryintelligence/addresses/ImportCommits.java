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

	/**
	 * Marca o lote como usado pela rota e devolve as linhas não ignoradas, na ordem original.
	 * @throws br.dev.deliveryintelligence.platform.NotFoundException lote inexistente ou de outro usuário
	 * @throws br.dev.deliveryintelligence.platform.ConflictException {@link #IMPORT_NOT_READY} ou
	 * {@link #IMPORT_ALREADY_COMMITTED}
	 */
	List<CommittedLine> commit(UUID userId, UUID batchId, UUID routeId);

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
