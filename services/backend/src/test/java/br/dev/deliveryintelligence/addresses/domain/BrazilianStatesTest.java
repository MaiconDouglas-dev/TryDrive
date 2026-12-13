package br.dev.deliveryintelligence.addresses.domain;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;

class BrazilianStatesTest {

	@ParameterizedTest
	@CsvSource({ "01310100,SP", "19999999,SP", "20040000,RJ", "69301000,RR", "69005000,AM", "69400000,AM",
			"68906000,AP", "70040000,DF", "73100000,DF", "72850000,GO", "74000000,GO", "76801000,RO", "99999999,RS" })
	void mapsPostalCodeToState(String cep, String uf) {
		assertThat(BrazilianStates.stateOfPostalCode(cep)).contains(uf);
	}

	@ParameterizedTest
	@CsvSource({ "00999999", "1234567", "abcdefgh" })
	void rejectsCodesOutsideAnyRange(String cep) {
		assertThat(BrazilianStates.stateOfPostalCode(cep)).isEmpty();
	}

}
