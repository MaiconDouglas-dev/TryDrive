package br.dev.deliveryintelligence.addresses.domain;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;

class AddressParserTest {

	@Test
	void parsesTheCommonCommaSeparatedFormat() {
		ParsedAddress a = AddressParser.parse("Rua das Palmeiras, 123 - Apto 45 - Centro, Campinas - SP, 13010-000");
		assertThat(a.street()).isEqualTo("Rua das Palmeiras");
		assertThat(a.number()).isEqualTo("123");
		assertThat(a.complement()).isEqualTo("Apto 45");
		assertThat(a.district()).isEqualTo("Centro");
		assertThat(a.city()).isEqualTo("Campinas");
		assertThat(a.state()).isEqualTo("SP");
		assertThat(a.postalCode()).isEqualTo("13010000");
		assertThat(a.unparsed()).isNull();
		assertThat(AddressCheck.lineIssues(a)).isEmpty();
	}

	@Test
	void parsesLabeledPlatformExport() {
		ParsedAddress a = AddressParser.parse(
				"Endereço: Av. Brasil, 1000 | Complemento: Bloco B Apto 34 | Bairro: Jardim América | Cidade: Curitiba/PR | CEP: 80010-123 | Pedido: MLB12345678");
		assertThat(a.street()).isEqualTo("Av. Brasil");
		assertThat(a.number()).isEqualTo("1000");
		assertThat(a.complement()).isEqualTo("Bloco B Apto 34");
		assertThat(a.district()).isEqualTo("Jardim América");
		assertThat(a.city()).isEqualTo("Curitiba");
		assertThat(a.state()).isEqualTo("PR");
		assertThat(a.parcelId()).isEqualTo("MLB12345678");
	}

	@ParameterizedTest
	@CsvSource(delimiter = ';', value = {
			"#BR123456789BR R. São Bento, 55, Centro, Recife/PE 50010-001; BR123456789BR",
			"Pedido 9140740885 - Rua X 12 - Centro - Recife PE - CEP: 50.010-524; 9140740885",
			"BR987654321BR Rua São Bento, 55, Centro, Recife/PE 50010-001; BR987654321BR" })
	void extractsParcelIds(String line, String parcel) {
		assertThat(AddressParser.parse(line).parcelId()).isEqualTo(parcel);
	}

	@Test
	void numbersInsideStreetNamesAreNotHouseNumbers() {
		ParsedAddress a = AddressParser.parse("R. 7 de Abril, 1078 - Boa Vista, Curitiba - PR, 80010-880");
		assertThat(a.street()).isEqualTo("R. 7 de Abril");
		assertThat(a.number()).isEqualTo("1078");
		ParsedAddress b = AddressParser.parse("Rua 10, 200, Centro, Goiânia - GO, 74000-100");
		assertThat(b.street()).isEqualTo("Rua 10");
		assertThat(b.number()).isEqualTo("200");
	}

	@Test
	void noNumberVariantsAreNormalized() {
		assertThat(AddressParser.parse("Rua Velha, s/n, Centro, Vitória - ES, 29010-000").number()).isEqualTo("S/N");
		assertThat(AddressParser.parse("Rua Velha, sn, Centro, Vitória - ES, 29010-000").number()).isEqualTo("S/N");
	}

	@Test
	void malformedLabeledPostalCodeIsFlaggedNotGuessed() {
		ParsedAddress a = AddressParser.parse("Rua X, 10, Centro, Campinas - SP, CEP 1301-0000");
		assertThat(a.postalCode()).isNull();
		assertThat(a.invalidPostalCode()).isTrue();
		assertThat(AddressCheck.lineIssues(a)).contains(AddressIssue.INVALID_CEP);
	}

	@Test
	void ambiguousDistrictAndCityGoToUnparsedInsteadOfBeingGuessed() {
		ParsedAddress a = AddressParser.parse("Estr. Velha 1650 Boa Vista Goiânia/GO 74000-872");
		assertThat(a.street()).isEqualTo("Estr. Velha");
		assertThat(a.number()).isEqualTo("1650");
		assertThat(a.state()).isEqualTo("GO");
		assertThat(a.city()).isNull();
		assertThat(a.district()).isNull();
		assertThat(a.unparsed()).isEqualTo("Boa Vista Goiânia");
		assertThat(AddressCheck.lineIssues(a)).containsExactly(AddressIssue.LOW_CONFIDENCE);
	}

	@Test
	void lowercaseTwoLetterWordsAreNotMistakenForStates() {
		ParsedAddress a = AddressParser.parse("Rua do Porto, 12, Centro, Rio de Janeiro");
		assertThat(a.state()).isNull();
	}

	@Test
	void blankAndControlCharactersAreSafe() {
		assertThat(AddressParser.parse("   ").street()).isNull();
		assertThat(AddressParser.parse("Rua A,\u0000 10, Centro, Campinas - SP, 13010-000").number()).isEqualTo("10");
	}

}
