package br.dev.deliveryintelligence.geocoding;

import java.util.List;

/**
 * @param candidates ordenados por confiança; vazio em {@code NOT_FOUND} e {@code OUT_OF_COVERAGE}
 */
public record GeocodingResult(Status status, List<GeocodeCandidate> candidates) {

	public enum Status {

		/** Um candidato claramente melhor e com confiança suficiente. */
		MATCHED,
		/**
		 * Há um melhor candidato, mas com confiança baixa (logradouro só parecido, CEP de outra região…): o app mostra o
		 * ponto e pede confirmação. Medido na CTO REVIEW 004: entregar esses casos como MATCHED gerava pontos a km.
		 */
		NEEDS_REVIEW,
		/** Dois ou mais candidatos parecidos em lugares diferentes: o usuário escolhe, nada é decidido em silêncio. */
		AMBIGUOUS,
		/** Na área coberta, mas nenhum logradouro parecido. */
		NOT_FOUND,
		/** Cidade fora da base carregada: não há como geocodificar com esta fonte. */
		OUT_OF_COVERAGE

	}

	public GeocodingResult {
		candidates = List.copyOf(candidates);
	}

	public static GeocodingResult of(Status status) {
		return new GeocodingResult(status, List.of());
	}

	public GeocodeCandidate best() {
		return candidates.isEmpty() ? null : candidates.get(0);
	}

}
