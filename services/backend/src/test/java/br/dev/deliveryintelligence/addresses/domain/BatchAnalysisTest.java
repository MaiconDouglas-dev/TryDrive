package br.dev.deliveryintelligence.addresses.domain;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.List;

import org.junit.jupiter.api.Test;

class BatchAnalysisTest {

	static BatchAnalysis.Line line(int no, String text) {
		return new BatchAnalysis.Line(no, AddressParser.parse(text), false, false);
	}

	@Test
	void parcelsForTheSameBuildingBecomeOneStopWithoutDiscardingAny() {
		var result = BatchAnalysis.analyze(List.of(
				line(1, "#BR111111111BR Rua das Palmeiras, 100 - Apto 11 - Centro, Campinas - SP, 13010-000"),
				line(2, "#BR222222222BR R. das Palmeiras, 100 - Apto 52 - Centro, Campinas - SP, 13010-000"),
				line(3, "#BR333333333BR Rua das Palmeiras, nº 100, Apto 103, Centro, Campinas/SP, CEP 13010-000"),
				line(4, "#BR444444444BR Rua das Palmeiras, 102, Centro, Campinas - SP, 13010-000")));
		assertThat(result.groups()).hasSize(2);
		assertThat(result.groups().get(0).lineNos()).containsExactly(1, 2, 3);
		assertThat(result.issues().values()).allMatch(java.util.Set::isEmpty);
	}

	@Test
	void sameParcelTwiceIsFlaggedOnBothLines() {
		String text = "#BR111111111BR Rua A, 1, Centro, Campinas - SP, 13010-000";
		var result = BatchAnalysis.analyze(List.of(line(1, text), line(2, text)));
		assertThat(result.issues().get(1)).contains(AddressIssue.DUPLICATE_PARCEL);
		assertThat(result.issues().get(2)).contains(AddressIssue.DUPLICATE_PARCEL);
	}

	@Test
	void ignoredLinesDoNotCountForDuplicatesOrStops() {
		String text = "Rua A, 1, Centro, Campinas - SP, 13010-000";
		var result = BatchAnalysis.analyze(List.of(line(1, text),
				new BatchAnalysis.Line(2, AddressParser.parse(text), true, false)));
		assertThat(result.issues().get(1)).doesNotContain(AddressIssue.POSSIBLE_DUPLICATE);
		assertThat(result.groups()).hasSize(1);
		assertThat(result.groupOfLine()).containsOnlyKeys(1);
	}

	@Test
	void linesWithoutNumberAreNeverMerged() {
		var result = BatchAnalysis.analyze(List.of(line(1, "Rua A, S/N, Centro, Campinas - SP, 13010-000"),
				line(2, "Rua A, S/N, Centro, Campinas - SP, 13010-000")));
		assertThat(result.groups()).isEmpty();
	}

	@Test
	void streetKeyExpandsAbbreviationsAndIgnoresAccents() {
		assertThat(AddressText.streetKey("R. Dr. José Bonifácio")).isEqualTo(AddressText.streetKey("Rua Doutor Jose Bonifacio"));
		assertThat(AddressText.streetKey("Av. Getúlio Vargas")).isEqualTo("AVENIDA GETULIO VARGAS");
	}

}
