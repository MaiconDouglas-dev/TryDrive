package br.dev.deliveryintelligence.geocoding;

import java.util.List;

/**
 * Um lugar possível para o endereço.
 *
 * @param confidence 0–1, comparável só entre candidatos do mesmo geocodificador
 * @param reasons por que a confiança é esta (ex.: {@code NUMBER_NOT_FOUND}, {@code CEP_MISMATCH})
 * @param provider de onde veio o ponto (ex.: {@code IBGE_CNEFE_2022})
 */
public record GeocodeCandidate(double latitude, double longitude, Precision precision, double confidence,
		String matchedStreet, Integer matchedNumber, String cep, String locality, List<String> reasons,
		String provider) {

	public GeocodeCandidate {
		reasons = List.copyOf(reasons);
	}

	@Override
	public String toString() {
		return "GeocodeCandidate[" + precision + ", " + confidence + ", " + reasons + "]"; // sem endereço nem coordenada
	}

}
