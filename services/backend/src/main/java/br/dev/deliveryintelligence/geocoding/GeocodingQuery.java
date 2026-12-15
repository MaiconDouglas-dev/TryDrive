package br.dev.deliveryintelligence.geocoding;

/**
 * Endereço já separado pelo parser. Campos podem vir vazios; o geocodificador explica o que faltou. Contém dado
 * pessoal de destinatário: nunca vai para log nem para mensagem de erro.
 *
 * @param complement complemento/entrada (bloco, apto, "fundos"…): usado para reconhecer KM, quadra e lote; não muda o
 * ponto
 * @param district bairro: desempate entre homônimos e motivo quando diverge
 * @param state UF (2 letras): restringe os municípios; UF fora da base ⇒ fora da cobertura
 */
public record GeocodingQuery(String street, String number, String complement, String district, String city,
		String state, String cep) {

	/** Atalho sem complemento, bairro e UF. */
	public static GeocodingQuery of(String street, String number, String cep, String city) {
		return new GeocodingQuery(street, number, null, null, city, null, cep);
	}

	@Override
	public String toString() {
		return "GeocodingQuery[redacted]";
	}

}
