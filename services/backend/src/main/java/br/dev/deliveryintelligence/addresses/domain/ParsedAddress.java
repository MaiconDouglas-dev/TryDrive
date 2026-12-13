package br.dev.deliveryintelligence.addresses.domain;

/**
 * Campos extraídos de uma linha. Valores como o usuário escreveu (aparados); comparação usa {@link AddressText}.
 *
 * @param unparsed texto que o parser não conseguiu classificar com segurança (mostrado ao usuário, nunca descartado)
 * @param streetTypeRecognized a rua começa com um tipo conhecido (Rua, Av., ...)
 * @param invalidPostalCode havia um CEP rotulado/aparente, mas malformado
 */
public record ParsedAddress(String street, String number, String complement, String district, String city,
		String state, String postalCode, String parcelId, String unparsed, boolean streetTypeRecognized,
		boolean invalidPostalCode) {

	public static ParsedAddress empty() {
		return new ParsedAddress(null, null, null, null, null, null, null, null, null, false, false);
	}

}
