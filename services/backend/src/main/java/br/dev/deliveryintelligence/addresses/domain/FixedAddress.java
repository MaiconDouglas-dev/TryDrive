package br.dev.deliveryintelligence.addresses.domain;

import java.util.Locale;

import br.dev.deliveryintelligence.platform.InvalidInputException;

/** Validação dos campos corrigidos à mão pelo usuário (sem passar pelo parser). */
public final class FixedAddress {

	private FixedAddress() {
	}

	public static ParsedAddress of(String street, String number, String complement, String district, String city,
			String state, String postalCode, String parcelId) {
		String s = text(street, 200, "street");
		InvalidInputException.check(s != null, "street", "Obrigatório.");
		String n = text(number, 20, "number");
		InvalidInputException.check(n != null, "number", "Obrigatório (use S/N se não houver).");
		if (AddressText.isNoNumber(n)) {
			n = "S/N";
		}
		String uf = text(state, 2, "state");
		InvalidInputException.check(uf == null || BrazilianStates.isUf(uf), "state", "UF inválida.");
		String cep = postalCode == null || postalCode.isBlank() ? null : postalCode.strip();
		InvalidInputException.check(cep == null || cep.matches("\\d{8}|\\d{5}-\\d{3}|\\d{2}\\.\\d{3}-\\d{3}"),
				"postalCode", "CEP deve ter 8 dígitos.");
		String parcel = text(parcelId, 60, "parcelId");
		InvalidInputException.check(parcel == null || parcel.matches("[A-Za-z0-9-]+"), "parcelId",
				"Use letras, números e hífen.");
		// Correção manual é confiável: rua sem tipo conhecido não gera LOW_CONFIDENCE.
		return new ParsedAddress(s, n, text(complement, 120, "complement"), text(district, 120, "district"),
				text(city, 120, "city"), uf == null ? null : uf.toUpperCase(Locale.ROOT),
				cep == null ? null : cep.replaceAll("\\D", ""), parcel, null, true, false);
	}

	private static String text(String raw, int max, String field) {
		if (raw == null || raw.isBlank()) {
			return null;
		}
		String value = raw.strip();
		InvalidInputException.check(value.length() <= max, field, "Máximo de " + max + " caracteres.");
		InvalidInputException.check(value.codePoints().noneMatch(Character::isISOControl), field, "Caracteres inválidos.");
		return value;
	}

}
