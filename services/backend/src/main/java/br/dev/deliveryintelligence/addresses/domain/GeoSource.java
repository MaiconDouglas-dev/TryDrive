package br.dev.deliveryintelligence.addresses.domain;

/** De onde veio o ponto escolhido de uma linha. */
public enum GeoSource {

	/** Geocodificador, resultado confiável (MATCHED). */
	GEOCODER,
	/** Candidato escolhido explicitamente pelo usuário. */
	CANDIDATE,
	/** Pino manual. */
	MANUAL,
	/** Memória privada do usuário (correção anterior para o mesmo endereço). */
	MEMORY

}
