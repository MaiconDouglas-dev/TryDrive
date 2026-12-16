package br.dev.deliveryintelligence.addresses.domain;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.api.Test;

/** CTO REVIEW 006, Missão 3: a chave da memória não junta lugares diferentes. */
class AddressMemoryKeyTest {

	static String key(String street, String number, String district, String city, String state, String cep) {
		return ImportLine.addressKeyOf(street, number, district, city, state, cep);
	}

	@Test
	void homonymStreetsInDifferentDistrictsHaveDifferentKeys() {
		assertThat(key("Rua Um", "10", "Vila Norte", "Campinas", "SP", null))
			.isNotEqualTo(key("Rua Um", "10", "Vila Sul", "Campinas", "SP", null));
	}

	@Test
	void homonymCitiesInDifferentStatesHaveDifferentKeys() {
		assertThat(key("Rua Um", "10", "Centro", "Bom Jesus", "PI", null))
			.isNotEqualTo(key("Rua Um", "10", "Centro", "Bom Jesus", "RS", null));
	}

	@Test
	void numberSuffixIsKept() {
		assertThat(key("Rua Um", "150A", "Centro", "Campinas", "SP", "13000000"))
			.isNotEqualTo(key("Rua Um", "150B", "Centro", "Campinas", "SP", "13000000"));
	}

	@Test
	void writingVariantsOfTheSamePlaceShareTheKey() {
		assertThat(key("R. Um", "10", "Centro", "Campinas", "SP", "13000000"))
			.isEqualTo(key("Rua Um", "10", "centro", "CAMPINAS", "sp", "13000000"));
	}

}
