package br.dev.deliveryintelligence.geocoding;

import org.springframework.boot.context.properties.ConfigurationProperties;

/**
 * Limiares e pesos do geocodificador (CTO REVIEW 005: configuráveis; os valores padrão são HIPÓTESES calibradas em
 * 2026-12-15 nas metades de desenvolvimento — ver docs/research/GEOCODING_RESEARCH.md §8).
 */
@ConfigurationProperties("di.geocoding")
public record GeocodingProperties(double matchThreshold, double minConfidence, double ambiguityMargin,
		double samePlaceMeters, double cepAreaMeters, double dispersedMeters, double noNumberFactor,
		double numberNotFoundFactor, double estimatedFactor, double streetSegmentFactor, double localityFactor,
		double cepBonus, double cepMismatchFactor, double typeMismatchFactor, double homonymFactor,
		double farFromCepFactor, double districtBonus, double snapFlagMeters, double snapReviewMeters) {

	public GeocodingProperties {
		matchThreshold = matchThreshold == 0 ? 0.70 : matchThreshold;
		minConfidence = minConfidence == 0 ? 0.25 : minConfidence;
		ambiguityMargin = ambiguityMargin == 0 ? 0.10 : ambiguityMargin;
		samePlaceMeters = samePlaceMeters == 0 ? 50 : samePlaceMeters;
		cepAreaMeters = cepAreaMeters == 0 ? 1000 : cepAreaMeters;
		dispersedMeters = dispersedMeters == 0 ? 30 : dispersedMeters;
		noNumberFactor = noNumberFactor == 0 ? 0.4 : noNumberFactor;
		numberNotFoundFactor = numberNotFoundFactor == 0 ? 0.6 : numberNotFoundFactor;
		estimatedFactor = estimatedFactor == 0 ? 0.85 : estimatedFactor;
		streetSegmentFactor = streetSegmentFactor == 0 ? 0.6 : streetSegmentFactor;
		localityFactor = localityFactor == 0 ? 0.3 : localityFactor;
		cepBonus = cepBonus == 0 ? 0.10 : cepBonus;
		cepMismatchFactor = cepMismatchFactor == 0 ? 0.7 : cepMismatchFactor;
		typeMismatchFactor = typeMismatchFactor == 0 ? 0.7 : typeMismatchFactor;
		homonymFactor = homonymFactor == 0 ? 0.7 : homonymFactor;
		farFromCepFactor = farFromCepFactor == 0 ? 0.5 : farFromCepFactor;
		districtBonus = districtBonus == 0 ? 0.05 : districtBonus;
		snapFlagMeters = snapFlagMeters == 0 ? 50 : snapFlagMeters;
		snapReviewMeters = snapReviewMeters == 0 ? 150 : snapReviewMeters;
	}

	/** Todos os padrões. */
	public static GeocodingProperties defaults() {
		return new GeocodingProperties(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0);
	}

}
