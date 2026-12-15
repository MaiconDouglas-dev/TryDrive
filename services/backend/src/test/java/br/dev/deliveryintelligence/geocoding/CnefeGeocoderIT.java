package br.dev.deliveryintelligence.geocoding;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.annotation.Import;
import org.springframework.jdbc.core.JdbcTemplate;

import br.dev.deliveryintelligence.TestcontainersConfiguration;
import br.dev.deliveryintelligence.geocoding.GeocodingResult.Status;

/**
 * Geocodificador CNEFE contra o schema {@code geo} real (V8), com ruas FICTÍCIAS montadas no teste (nenhum endereço
 * real). Regras da CTO REVIEW 004: ponto de rua/face/localidade nunca vira imóvel; ambiguidade não é decidida em silêncio;
 * fora da base é OUT_OF_COVERAGE.
 */
@SpringBootTest
@Import(TestcontainersConfiguration.class)
class CnefeGeocoderIT {

	static final int CAMPINAS = 3509502;

	static final int SAO_PAULO = 3550308;

	@Autowired
	GeocodingPort geocoder;

	@Autowired
	JdbcTemplate jdbc;

	@BeforeEach
	void fixtures() {
		jdbc.update("DELETE FROM geo.cnefe_street");
		jdbc.update("DELETE FROM geo.coverage_municipality");
		jdbc.update("INSERT INTO geo.coverage_municipality VALUES (?, 'CAMPINAS', 'SP'), (?, 'SAO PAULO', 'SP')", CAMPINAS,
				SAO_PAULO);
		long alfa = street(CAMPINAS, "RUA", "DOUTOR", "ALFA BETA FICTICIA");
		building(alfa, 436, "13000001", 1, -22.88000, -47.11000);
		building(alfa, 438, "13000001", 1, -22.88010, -47.11010);
		building(alfa, 442, "13000001", 1, -22.88030, -47.11030);
		building(alfa, 500, "13000001", 3, -22.88100, -47.11100); // coordenada estimada pelo IBGE
		building(alfa, 600, "13000001", 4, -22.88200, -47.11200); // só face de quadra

		// Dois logradouros com o mesmo nome no mesmo município, ~3 km um do outro
		long gamaNorte = street(CAMPINAS, "RUA", "", "GAMA FICTICIA");
		building(gamaNorte, 10, "13000010", 1, -22.85000, -47.05000);
		long gamaSul = street(CAMPINAS, "RUA", "", "GAMA FICTICIA ");
		jdbc.update("UPDATE geo.cnefe_street SET name_key = 'GAMA FICTICIA', full_key = 'RUA GAMA FICTICIA' WHERE id = ?",
				gamaSul);
		building(gamaSul, 10, "13000020", 1, -22.87700, -47.05000);

		long delta = street(SAO_PAULO, "AVENIDA", "", "DELTA FICTICIA");
		building(delta, 100, "01000100", 1, -23.55000, -46.63000);
	}

	long street(int municipio, String tipo, String titulo, String nome) {
		String full = (tipo + " " + (titulo.isEmpty() ? "" : titulo + " ") + nome).trim().replaceAll(" +", " ");
		return jdbc.queryForObject("""
				INSERT INTO geo.cnefe_street (municipio, tipo, titulo, nome, full_key, name_key, addresses)
				VALUES (?, ?, ?, ?, ?, ?, 1) RETURNING id""", Long.class, municipio, tipo, titulo, nome, full, nome.trim());
	}

	void building(long street, int numero, String cep, int nv, double lat, double lon) {
		jdbc.update("""
				INSERT INTO geo.cnefe_building (street_id, numero, modificador, cep, localidade, units, nv_best, geom)
				VALUES (?, ?, '', ?, 'BAIRRO FICTICIO', 1, ?, ST_SetSRID(ST_MakePoint(?, ?), 4326)::geography)""", street,
				numero, cep, nv, lon, lat);
	}

	@Test
	void abbreviationsAndCepMatchTheBuilding() {
		GeocodingResult r = geocoder.geocode(new GeocodingQuery("R. Dr. Alfa Beta Fictícia", "438", "13000-001", "Campinas"));
		assertThat(r.status()).isEqualTo(Status.MATCHED);
		GeocodeCandidate best = r.best();
		assertThat(best.precision()).isEqualTo(Precision.ROOFTOP);
		assertThat(best.matchedNumber()).isEqualTo(438);
		assertThat(best.latitude()).isCloseTo(-22.88010, org.assertj.core.data.Offset.offset(1e-6));
		assertThat(best.confidence()).isGreaterThanOrEqualTo(0.9);
		assertThat(best.reasons()).isEmpty();
	}

	@Test
	void streetWithoutTitleOrTypeIsStillFound() {
		GeocodingResult r = geocoder.geocode(new GeocodingQuery("Alfa Beta Ficticia", "438", null, "Campinas"));
		assertThat(r.status()).isEqualTo(Status.MATCHED);
		assertThat(r.best().matchedNumber()).isEqualTo(438);
		assertThat(r.best().precision()).isEqualTo(Precision.ROOFTOP);
	}

	@Test
	void typoIsToleratedButFlagged() {
		GeocodingResult r = geocoder.geocode(new GeocodingQuery("Rua Dr Alfa Betta Ficticia", "438", null, "Campinas"));
		assertThat(r.best().matchedNumber()).isEqualTo(438);
		assertThat(r.best().reasons()).contains("STREET_APPROXIMATE");
		assertThat(r.best().confidence()).isLessThan(1.0);
	}

	@Test
	void missingNumberUsesANeighbourButNeverAsTheBuilding() {
		GeocodingResult r = geocoder.geocode(new GeocodingQuery("Rua Doutor Alfa Beta Ficticia", "440", null, "Campinas"));
		GeocodeCandidate best = r.best();
		assertThat(best.precision()).isEqualTo(Precision.STREET_SEGMENT);
		assertThat(best.precision().isBuilding()).isFalse();
		assertThat(best.matchedNumber()).isIn(438, 442); // mesma paridade
		assertThat(best.reasons()).contains("NUMBER_NOT_FOUND");
	}

	@Test
	void ibgeLevelsKeepTheirPrecision() {
		assertThat(geocoder.geocode(new GeocodingQuery("Rua Doutor Alfa Beta Ficticia", "500", null, "Campinas")).best()
			.precision()).isEqualTo(Precision.ROOFTOP_ESTIMATED);
		GeocodeCandidate face = geocoder
			.geocode(new GeocodingQuery("Rua Doutor Alfa Beta Ficticia", "600", null, "Campinas")).best();
		assertThat(face.precision()).isEqualTo(Precision.STREET_SEGMENT); // nível 4 nunca é imóvel
		assertThat(face.precision().isBuilding()).isFalse();
	}

	@Test
	void noNumberGivesOnlyAStreetPoint() {
		GeocodeCandidate best = geocoder
			.geocode(new GeocodingQuery("Rua Doutor Alfa Beta Ficticia", "S/N", null, "Campinas")).best();
		assertThat(best.precision()).isEqualTo(Precision.STREET);
		assertThat(best.reasons()).contains("NO_NUMBER");
	}

	@Test
	void cityOutsideTheLoadedBaseIsOutOfCoverage() {
		assertThat(geocoder.geocode(new GeocodingQuery("Rua Alfa Beta Ficticia", "438", null, "Curitiba")).status())
			.isEqualTo(Status.OUT_OF_COVERAGE);
	}

	@Test
	void unknownStreetIsNotFound() {
		GeocodingResult r = geocoder.geocode(new GeocodingQuery("Rua Inexistente Zzz", "1", null, "Campinas"));
		assertThat(r.status()).isEqualTo(Status.NOT_FOUND);
		assertThat(r.candidates()).isEmpty();
	}

	@Test
	void sameNameInTwoPlacesIsAmbiguousUntilTheCepDecides() {
		GeocodingResult ambiguous = geocoder.geocode(new GeocodingQuery("Rua Gama Ficticia", "10", null, "Campinas"));
		assertThat(ambiguous.status()).isEqualTo(Status.AMBIGUOUS);
		assertThat(ambiguous.candidates()).hasSize(2);

		GeocodingResult withCep = geocoder.geocode(new GeocodingQuery("Rua Gama Ficticia", "10", "13000020", "Campinas"));
		assertThat(withCep.status()).isEqualTo(Status.MATCHED);
		assertThat(withCep.best().cep()).isEqualTo("13000020");
		assertThat(withCep.best().latitude()).isCloseTo(-22.877, org.assertj.core.data.Offset.offset(1e-6));
	}

	@Test
	void merelySimilarStreetNeedsReviewInsteadOfMatching() {
		// nome que só contém o nome de uma rua existente: candidato possível, mas nunca afirmado
		GeocodingResult r = geocoder.geocode(new GeocodingQuery("Rua Alfa Beta Outra Coisa Longa", "438", null, "Campinas"));
		assertThat(r.status()).isIn(Status.NEEDS_REVIEW, Status.NOT_FOUND);
		if (r.status() == Status.NEEDS_REVIEW) {
			assertThat(r.best().confidence()).isLessThan(0.70);
		}
	}

	@Test
	void withoutCityAnUnknownStreetInTheCepMunicipalityIsNotFound() {
		// sem cidade, o CEP leva a São Paulo, onde essa rua não existe: não "acha" a homônima de outra cidade
		assertThat(geocoder.geocode(new GeocodingQuery("Rua Doutor Alfa Beta Ficticia", "438", "01000100", null)).status())
			.isEqualTo(Status.NOT_FOUND);
	}

	@Test
	void homonymFarFromTheGivenCepAreaNeedsReview() {
		// Cidade Campinas, mas CEP 01000100 é da Av. Delta (São Paulo, ~90 km): a rua de Campinas está fora dessa área
		GeocodingResult r = geocoder.geocode(new GeocodingQuery("Rua Doutor Alfa Beta Ficticia", "438", "01000100", "Campinas"));
		assertThat(r.status()).isEqualTo(Status.NEEDS_REVIEW);
		assertThat(r.best().reasons()).contains("CEP_MISMATCH", "FAR_FROM_CEP_AREA");
	}

	@Test
	void typedStreetTypeThatDiffersAlwaysNeedsReview() {
		GeocodingResult r = geocoder.geocode(new GeocodingQuery("Travessa Doutor Alfa Beta Ficticia", "438", null, "Campinas"));
		assertThat(r.status()).isEqualTo(Status.NEEDS_REVIEW);
		assertThat(r.best().reasons()).contains("STREET_TYPE_MISMATCH");
	}

	@Test
	void divergentCepLowersConfidenceAndIsExplained() {
		GeocodeCandidate best = geocoder
			.geocode(new GeocodingQuery("Rua Doutor Alfa Beta Ficticia", "438", "13999999", "Campinas")).best();
		assertThat(best.reasons()).contains("CEP_MISMATCH");
		assertThat(best.confidence()).isLessThan(0.8);
		// CEP inexistente na base (provável erro de digitação), rua e número exatos: segue MATCHED, com o motivo exposto
		assertThat(geocoder.geocode(new GeocodingQuery("Rua Doutor Alfa Beta Ficticia", "438", "13999999", "Campinas"))
			.status()).isEqualTo(Status.MATCHED);
	}

	@Test
	void withoutCityTheCepPicksTheMunicipality() {
		GeocodingResult r = geocoder.geocode(new GeocodingQuery("Av. Delta Ficticia", "100", "01000-100", null));
		assertThat(r.status()).isEqualTo(Status.MATCHED);
		assertThat(r.best().matchedStreet()).isEqualTo("AVENIDA DELTA FICTICIA");
	}

	@Test
	void queryNeverPrintsTheAddress() {
		assertThat(new GeocodingQuery("Rua X", "1", "13000001", "Campinas").toString()).doesNotContain("Rua X", "13000001");
	}

}
