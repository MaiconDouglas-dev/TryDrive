package br.dev.deliveryintelligence.geocoding;

/** Endereço → candidatos de localização. Implementações: {@code CnefeGeocoder} (local); externas só se autorizadas. */
public interface GeocodingPort {

	GeocodingResult geocode(GeocodingQuery query);

}
