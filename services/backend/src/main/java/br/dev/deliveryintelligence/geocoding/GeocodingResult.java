package br.dev.deliveryintelligence.geocoding;

import java.time.Instant;
import java.util.List;

/**
 * @param candidates ordenados (determinístico); vazio quando não há o que mostrar
 * @param provenance fonte, versão da base e data da carga (null quando a base está indisponível)
 */
public record GeocodingResult(Status status, List<GeocodeCandidate> candidates, Provenance provenance) {

	public enum Status {

		/** Um candidato claramente melhor, com precisão de imóvel e confiança suficiente. */
		MATCHED,
		/**
		 * Há um melhor candidato, mas com confiança baixa ou sinal de risco (logradouro só parecido, número não
		 * encontrado, coordenada estimada, CEP de outra região…): o app mostra o ponto e pede confirmação.
		 */
		NEEDS_REVIEW,
		/** Dois ou mais candidatos parecidos em lugares diferentes: o usuário escolhe, nada é decidido em silêncio. */
		AMBIGUOUS,
		/** Na área coberta, mas nenhum logradouro parecido. */
		NOT_FOUND,
		/** Cidade ou UF fora da base carregada: esta fonte não tem como geocodificar. */
		OUT_OF_COVERAGE,
		/** O schema existe mas nenhuma base foi carregada (ambiente sem o CNEFE). */
		NOT_LOADED,
		/** Erro ao consultar a base (banco fora, timeout): tentar de novo depois. */
		UNAVAILABLE

	}

	/** De onde veio a resposta. {@code datasetVersion} identifica os arquivos carregados (município + hash). */
	public record Provenance(String provider, String datasetVersion, Instant loadedAt) {
	}

	public GeocodingResult {
		candidates = List.copyOf(candidates);
	}

	public static GeocodingResult of(Status status, Provenance provenance) {
		return new GeocodingResult(status, List.of(), provenance);
	}

	public GeocodeCandidate best() {
		return candidates.isEmpty() ? null : candidates.get(0);
	}

}
