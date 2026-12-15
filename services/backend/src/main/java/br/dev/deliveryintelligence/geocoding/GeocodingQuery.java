package br.dev.deliveryintelligence.geocoding;

/**
 * Endereço já separado pelo parser (ciclo 4). Campos podem vir vazios; o geocodificador explica o que faltou.
 * Contém dado pessoal de destinatário: nunca vai para log.
 */
public record GeocodingQuery(String street, String number, String cep, String city) {

	@Override
	public String toString() {
		return "GeocodingQuery[redacted]";
	}

}
