package br.dev.deliveryintelligence.addresses.domain;

import java.util.EnumSet;
import java.util.Set;

/** Problemas que dependem só da própria linha. */
public final class AddressCheck {

	private AddressCheck() {
	}

	public static Set<AddressIssue> lineIssues(ParsedAddress a) {
		Set<AddressIssue> issues = EnumSet.noneOf(AddressIssue.class);
		if (a.street() == null) {
			issues.add(AddressIssue.MISSING_STREET);
		}
		if (a.number() == null) {
			issues.add(AddressIssue.MISSING_NUMBER);
		}
		else if (AddressText.isNoNumber(a.number())) {
			issues.add(AddressIssue.NO_NUMBER);
		}
		if (a.invalidPostalCode()) {
			issues.add(AddressIssue.INVALID_CEP);
		}
		else if (a.postalCode() != null) {
			var owner = BrazilianStates.stateOfPostalCode(a.postalCode());
			if (owner.isEmpty()) {
				issues.add(AddressIssue.INVALID_CEP);
			}
			else if (a.state() != null && !owner.get().equals(a.state())) {
				issues.add(AddressIssue.CEP_STATE_MISMATCH);
			}
		}
		if (a.postalCode() == null) {
			if (a.city() == null) {
				issues.add(AddressIssue.MISSING_LOCALITY); // inclusive com CEP inválido: nada sobra para localizar
			}
			else if (!a.invalidPostalCode()) {
				issues.add(AddressIssue.MISSING_CEP);
			}
		}
		if (a.unparsed() != null || (a.street() != null && !a.streetTypeRecognized())) {
			issues.add(AddressIssue.LOW_CONFIDENCE);
		}
		return issues;
	}

	/**
	 * Chave da parada: rua + número + (CEP ou cidade/UF), sem complemento — apartamentos do mesmo prédio são a
	 * mesma parada. Nula quando não dá para agrupar com segurança (sem rua, sem número ou S/N).
	 */
	public static String stopKey(ParsedAddress a) {
		if (a.street() == null || a.number() == null || AddressText.isNoNumber(a.number())) {
			return null;
		}
		String locality = a.postalCode() != null ? a.postalCode()
				: a.city() != null ? AddressText.fold(a.city()) + "/" + (a.state() == null ? "" : a.state()) : null;
		if (locality == null) {
			return null;
		}
		return AddressText.streetKey(a.street()) + "|" + AddressText.numberKey(a.number()) + "|" + locality;
	}

}
