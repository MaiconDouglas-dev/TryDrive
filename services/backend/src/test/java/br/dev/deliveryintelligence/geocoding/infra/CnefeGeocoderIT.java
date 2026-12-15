package br.dev.deliveryintelligence.geocoding.infra;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.data.Offset.offset;

import java.util.List;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.annotation.Import;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.jdbc.datasource.DriverManagerDataSource;

import br.dev.deliveryintelligence.TestcontainersConfiguration;
import br.dev.deliveryintelligence.geocoding.GeocodeCandidate;
import br.dev.deliveryintelligence.geocoding.GeocodingProperties;
import br.dev.deliveryintelligence.geocoding.GeocodingQuery;
import br.dev.deliveryintelligence.geocoding.GeocodingResult;
import br.dev.deliveryintelligence.geocoding.GeocodingResult.Status;
import br.dev.deliveryintelligence.geocoding.Precision;
import ch.qos.logback.classic.Logger;
import ch.qos.logback.classic.spi.ILoggingEvent;
import ch.qos.logback.core.read.ListAppender;

/**
 * Geocodificador CNEFE contra o schema {@code geo} real (V8/V9), com ruas FICTÍCIAS montadas no teste (nenhum endereço
 * real). Regras das CTO REVIEW 004/005: ponto de rua/face/localidade nunca vira imóvel; ambiguidade e baixa confiança
 * não são decididas em silêncio; fora da base é OUT_OF_COVERAGE; base vazia e base fora do ar são estados distintos.
 */
@SpringBootTest
@Import(TestcontainersConfiguration.class)
public class CnefeGeocoderIT {

	public static final int CAMPINAS = 3509502;

	public static final int SAO_PAULO = 3550308;

	@Autowired
	CnefeGeocoder geocoder;

	@Autowired
	JdbcTemplate jdbc;

	@BeforeEach
	void fixtures() {
		loadFixtures(jdbc);
		geocoder.refreshProvenance();
	}

	/** Base fictícia compartilhada com os testes de importação e ponta a ponta. */
	public static void loadFixtures(JdbcTemplate jdbc) {
		jdbc.update("DELETE FROM geo.cnefe_street");
		jdbc.update("DELETE FROM geo.coverage_municipality");
		jdbc.update("DELETE FROM geo.cnefe_load");
		jdbc.update("INSERT INTO geo.cnefe_load (source_file, sha256, municipio, rows_read) VALUES "
				+ "('3509502_FICTICIO.zip', repeat('a', 64), ?, 10), ('3550308_FICTICIO.zip', repeat('b', 64), ?, 10)",
				CAMPINAS, SAO_PAULO);
		jdbc.update("INSERT INTO geo.coverage_municipality VALUES (?, 'CAMPINAS', 'SP'), (?, 'SAO PAULO', 'SP')", CAMPINAS,
				SAO_PAULO);
		long alfa = street(jdbc, CAMPINAS, "RUA", "DOUTOR", "ALFA BETA FICTICIA");
		building(jdbc, alfa, 436, "", 0, "13000001", "JARDIM UM", 1, 0, -22.88000, -47.11000);
		building(jdbc, alfa, 438, "", 0, "13000001", "JARDIM UM", 1, 0, -22.88010, -47.11010);
		building(jdbc, alfa, 442, "", 0, "13000001", "JARDIM UM", 1, 0, -22.88030, -47.11030);
		building(jdbc, alfa, 500, "", 0, "13000001", "JARDIM UM", 3, 0, -22.88100, -47.11100); // estimada pelo IBGE
		building(jdbc, alfa, 600, "", 0, "13000001", "JARDIM UM", 4, 0, -22.88200, -47.11200); // só face de quadra
		building(jdbc, alfa, 700, "", 0, "13000001", "JARDIM UM", 1, 45, -22.88300, -47.11300); // pontos espalhados
		// mesmo número 800 em dois grupos a ~500 m: duas entradas/imóveis distintos
		building(jdbc, alfa, 800, "", 0, "13000001", "JARDIM UM", 1, 0, -22.88400, -47.11400);
		building(jdbc, alfa, 800, "", 1, "13000001", "JARDIM UM", 1, 0, -22.88850, -47.11400);

		// Dois logradouros com o mesmo nome no mesmo município, ~3 km um do outro, bairros diferentes
		long gamaNorte = street(jdbc, CAMPINAS, "RUA", "", "GAMA FICTICIA");
		building(jdbc, gamaNorte, 10, "", 0, "13000010", "VILA NORTE", 1, 0, -22.85000, -47.05000);
		long gamaSul = street(jdbc, CAMPINAS, "RUA", "", "GAMA FICTICIA ");
		jdbc.update("UPDATE geo.cnefe_street SET name_key = 'GAMA FICTICIA', full_key = 'RUA GAMA FICTICIA' WHERE id = ?",
				gamaSul);
		building(jdbc, gamaSul, 10, "", 0, "13000020", "VILA SUL", 1, 0, -22.87700, -47.05000);

		long rodovia = street(jdbc, CAMPINAS, "RODOVIA", "", "EPSILON FICTICIA");
		building(jdbc, rodovia, 12, "KM", 0, "13000030", "ZONA RURAL", 1, 0, -22.95000, -47.20000);
		building(jdbc, rodovia, 12, "", 0, "13000030", "ZONA RURAL", 1, 0, -22.90000, -47.15000);

		long delta = street(jdbc, SAO_PAULO, "AVENIDA", "", "DELTA FICTICIA");
		building(jdbc, delta, 100, "", 0, "01000100", "CENTRO", 1, 0, -23.55000, -46.63000);
	}

	static long street(JdbcTemplate jdbc, int municipio, String tipo, String titulo, String nome) {
		String full = (tipo + " " + (titulo.isEmpty() ? "" : titulo + " ") + nome).trim().replaceAll(" +", " ");
		return jdbc.queryForObject("""
				INSERT INTO geo.cnefe_street (municipio, tipo, titulo, nome, full_key, name_key, addresses)
				VALUES (?, ?, ?, ?, ?, ?, 1) RETURNING id""", Long.class, municipio, tipo, titulo, nome, full, nome.trim());
	}

	static void building(JdbcTemplate jdbc, long street, int numero, String modificador, int cluster, String cep,
			String localidade, int nv, double spread, double lat, double lon) {
		jdbc.update("""
				INSERT INTO geo.cnefe_building (street_id, numero, modificador, cluster, cep, localidade, units, nv_best,
				                                spread_m, geom)
				VALUES (?, ?, ?, ?, ?, ?, 1, ?, ?, ST_SetSRID(ST_MakePoint(?, ?), 4326)::geography)""", street, numero,
				modificador, cluster, cep, localidade, nv, spread, lon, lat);
	}

	GeocodingResult geocode(String street, String number, String cep, String city) {
		return geocoder.geocode(GeocodingQuery.of(street, number, cep, city));
	}

	@Test
	void abbreviationsAndCepMatchTheBuilding() {
		GeocodingResult r = geocode("R. Dr. Alfa Beta Fictícia", "438", "13000-001", "Campinas");
		assertThat(r.status()).isEqualTo(Status.MATCHED);
		GeocodeCandidate best = r.best();
		assertThat(best.precision()).isEqualTo(Precision.ROOFTOP);
		assertThat(best.matchedNumber()).isEqualTo(438);
		assertThat(best.latitude()).isCloseTo(-22.88010, offset(1e-6));
		assertThat(best.confidence()).isGreaterThanOrEqualTo(0.9);
		assertThat(best.reasons()).isEmpty();
		assertThat(best.provider()).isEqualTo("IBGE_CNEFE_2022");
	}

	@Test
	void resultCarriesProvenance() {
		GeocodingResult r = geocode("Rua Doutor Alfa Beta Ficticia", "438", null, "Campinas");
		assertThat(r.provenance().provider()).isEqualTo("IBGE_CNEFE_2022");
		assertThat(r.provenance().datasetVersion()).isEqualTo("3509502:aaaaaaaaaaaa;3550308:bbbbbbbbbbbb");
		assertThat(r.provenance().loadedAt()).isNotNull();
	}

	@Test
	void streetWithoutTitleOrTypeIsStillFound() {
		GeocodingResult r = geocode("Alfa Beta Ficticia", "438", null, "Campinas");
		assertThat(r.status()).isEqualTo(Status.MATCHED);
		assertThat(r.best().matchedNumber()).isEqualTo(438);
	}

	@Test
	void typoIsToleratedButFlagged() {
		GeocodingResult r = geocode("Rua Dr Alfa Betta Ficticia", "438", null, "Campinas");
		assertThat(r.best().matchedNumber()).isEqualTo(438);
		assertThat(r.best().reasons()).contains("STREET_APPROXIMATE");
		assertThat(r.best().confidence()).isLessThan(1.0);
	}

	@Test
	void missingNumberUsesANeighbourButNeverAsTheBuildingAndNeedsReview() {
		GeocodingResult r = geocode("Rua Doutor Alfa Beta Ficticia", "440", null, "Campinas");
		assertThat(r.status()).isEqualTo(Status.NEEDS_REVIEW);
		assertThat(r.best().precision()).isEqualTo(Precision.STREET_SEGMENT);
		assertThat(r.best().matchedNumber()).isIn(438, 442); // mesma paridade
		assertThat(r.best().reasons()).contains("NUMBER_NOT_FOUND");
	}

	@Test
	void estimatedAndBlockFaceCoordinatesNeverMatchAutomatically() {
		GeocodingResult estimated = geocode("Rua Doutor Alfa Beta Ficticia", "500", null, "Campinas");
		assertThat(estimated.best().precision()).isEqualTo(Precision.ROOFTOP_ESTIMATED);
		assertThat(estimated.status()).isEqualTo(Status.NEEDS_REVIEW);
		GeocodingResult face = geocode("Rua Doutor Alfa Beta Ficticia", "600", null, "Campinas");
		assertThat(face.best().precision()).isEqualTo(Precision.STREET_SEGMENT);
		assertThat(face.status()).isEqualTo(Status.NEEDS_REVIEW);
	}

	@Test
	void numberSuffixUsesTheBaseNumberButNeedsReview() {
		GeocodingResult r = geocode("Rua Doutor Alfa Beta Ficticia", "438A", null, "Campinas");
		assertThat(r.best().matchedNumber()).isEqualTo(438);
		assertThat(r.best().reasons()).contains("NUMBER_SUFFIX_IGNORED");
		assertThat(r.status()).isEqualTo(Status.NEEDS_REVIEW);
	}

	@Test
	void kilometerMarkSearchesTheKmPointNotTheHouseNumber() {
		GeocodeCandidate km = geocode("Rodovia Epsilon Ficticia", "KM 12", null, "Campinas").best();
		assertThat(km.latitude()).isCloseTo(-22.95, offset(1e-6));
		assertThat(km.reasons()).contains("KILOMETER_MARK");
		GeocodeCandidate house = geocode("Rodovia Epsilon Ficticia", "12", null, "Campinas").best();
		assertThat(house.latitude()).isCloseTo(-22.90, offset(1e-6));
	}

	@Test
	void blockAndLotAddressGivesOnlyTheStreet() {
		GeocodingResult r = geocode("Rua Doutor Alfa Beta Ficticia", "QD 3 LT 5", null, "Campinas");
		assertThat(r.best().precision()).isEqualTo(Precision.STREET);
		assertThat(r.best().reasons()).contains("LOT_BLOCK_ADDRESS");
		assertThat(r.status()).isEqualTo(Status.NEEDS_REVIEW);
	}

	@Test
	void noNumberGivesOnlyAStreetPoint() {
		GeocodingResult r = geocode("Rua Doutor Alfa Beta Ficticia", "S/N", null, "Campinas");
		assertThat(r.best().precision()).isEqualTo(Precision.STREET);
		assertThat(r.best().reasons()).contains("NO_NUMBER");
		assertThat(r.status()).isEqualTo(Status.NEEDS_REVIEW);
	}

	@Test
	void sameNumberInTwoDistantGroupsIsAmbiguous() {
		GeocodingResult r = geocode("Rua Doutor Alfa Beta Ficticia", "800", "13000001", "Campinas");
		assertThat(r.status()).isEqualTo(Status.AMBIGUOUS);
		assertThat(r.candidates()).hasSize(2);
		assertThat(r.candidates()).extracting(GeocodeCandidate::matchedNumber).containsOnly(800);
	}

	@Test
	void dispersedPointsInOneGroupNeedReview() {
		GeocodingResult r = geocode("Rua Doutor Alfa Beta Ficticia", "700", "13000001", "Campinas");
		assertThat(r.best().reasons()).contains("DISPERSED_POINTS");
		assertThat(r.status()).isEqualTo(Status.NEEDS_REVIEW);
	}

	@Test
	void cityOrStateOutsideTheLoadedBaseIsOutOfCoverage() {
		assertThat(geocode("Rua Alfa Beta Ficticia", "438", null, "Curitiba").status()).isEqualTo(Status.OUT_OF_COVERAGE);
		assertThat(geocoder.geocode(new GeocodingQuery("Rua Alfa Beta Ficticia", "438", null, null, "Campinas", "PR", null))
			.status()).isEqualTo(Status.OUT_OF_COVERAGE);
		assertThat(geocoder.geocode(new GeocodingQuery("Rua Doutor Alfa Beta Ficticia", "438", null, null, "Campinas", "SP",
				null)).status()).isEqualTo(Status.MATCHED);
	}

	@Test
	void unknownStreetIsNotFound() {
		GeocodingResult r = geocode("Rua Inexistente Zzz", "1", null, "Campinas");
		assertThat(r.status()).isEqualTo(Status.NOT_FOUND);
		assertThat(r.candidates()).isEmpty();
	}

	@Test
	void sameNameInTwoPlacesIsAmbiguousUntilCepOrDistrictDecides() {
		assertThat(geocode("Rua Gama Ficticia", "10", null, "Campinas").status()).isEqualTo(Status.AMBIGUOUS);

		GeocodingResult withCep = geocode("Rua Gama Ficticia", "10", "13000020", "Campinas");
		assertThat(withCep.status()).isEqualTo(Status.MATCHED);
		assertThat(withCep.best().latitude()).isCloseTo(-22.877, offset(1e-6));

		GeocodingResult withDistrict = geocoder
			.geocode(new GeocodingQuery("Rua Gama Ficticia", "10", null, "Vila Sul", "Campinas", null, null));
		assertThat(withDistrict.best().latitude()).isCloseTo(-22.877, offset(1e-6));
		assertThat(withDistrict.best().reasons()).contains("HOMONYM_RESOLVED_BY_DISTRICT");
		assertThat(withDistrict.status()).isEqualTo(Status.NEEDS_REVIEW); // bairro desempata, mas não basta para afirmar
	}

	@Test
	void knownButDivergentCepNeedsReview() {
		GeocodingResult r = geocode("Rua Doutor Alfa Beta Ficticia", "438", "13000010", "Campinas");
		assertThat(r.best().reasons()).contains("CEP_MISMATCH");
		assertThat(r.status()).isEqualTo(Status.NEEDS_REVIEW);
	}

	@Test
	void cepAbsentFromTheBaseIsProbablyATypoAndDoesNotBlock() {
		GeocodingResult r = geocode("Rua Doutor Alfa Beta Ficticia", "438", "13999999", "Campinas");
		assertThat(r.best().reasons()).contains("CEP_NOT_IN_BASE").doesNotContain("CEP_MISMATCH");
		assertThat(r.status()).isEqualTo(Status.MATCHED);
	}

	@Test
	void homonymFarFromTheGivenCepAreaNeedsReview() {
		GeocodingResult r = geocode("Rua Doutor Alfa Beta Ficticia", "438", "01000100", "Campinas");
		assertThat(r.status()).isEqualTo(Status.NEEDS_REVIEW);
		assertThat(r.best().reasons()).contains("CEP_MISMATCH", "FAR_FROM_CEP_AREA");
	}

	@Test
	void typedStreetTypeThatDiffersAlwaysNeedsReview() {
		GeocodingResult r = geocode("Travessa Doutor Alfa Beta Ficticia", "438", null, "Campinas");
		assertThat(r.status()).isEqualTo(Status.NEEDS_REVIEW);
		assertThat(r.best().reasons()).contains("STREET_TYPE_MISMATCH");
	}

	@Test
	void withoutCityTheCepPicksTheMunicipality() {
		GeocodingResult r = geocode("Av. Delta Ficticia", "100", "01000-100", null);
		assertThat(r.status()).isEqualTo(Status.MATCHED);
		assertThat(r.best().matchedStreet()).isEqualTo("AVENIDA DELTA FICTICIA");
		assertThat(geocode("Rua Doutor Alfa Beta Ficticia", "438", "01000100", null).status()).isEqualTo(Status.NOT_FOUND);
	}

	@Test
	void candidateOrderIsDeterministic() {
		List<GeocodeCandidate> first = geocode("Rua Gama Ficticia", "10", null, "Campinas").candidates();
		for (int i = 0; i < 5; i++) {
			assertThat(geocode("Rua Gama Ficticia", "10", null, "Campinas").candidates()).isEqualTo(first);
		}
	}

	@Test
	void emptyBaseIsNotLoadedNotNotFound() {
		jdbc.update("DELETE FROM geo.cnefe_load");
		geocoder.refreshProvenance();
		assertThat(geocode("Rua Doutor Alfa Beta Ficticia", "438", null, "Campinas").status())
			.isEqualTo(Status.NOT_LOADED);
	}

	@Test
	void databaseFailureIsUnavailableAndNeverLogsTheAddress() {
		Logger logger = (Logger) LoggerFactory.getLogger(CnefeGeocoder.class);
		ListAppender<ILoggingEvent> appender = new ListAppender<>();
		appender.start();
		logger.addAppender(appender);
		try {
			var broken = new CnefeGeocoder(
					JdbcClient.create(new DriverManagerDataSource("jdbc:postgresql://127.0.0.1:1/nada", "x", "y")),
					GeocodingProperties.defaults());
			GeocodingResult r = broken
				.geocode(GeocodingQuery.of("Rua Segredo Do Destinatario", "77", "13000001", "Campinas"));
			assertThat(r.status()).isEqualTo(Status.UNAVAILABLE);
			assertThat(r.candidates()).isEmpty();
			assertThat(appender.list).isNotEmpty();
			assertThat(appender.list).allSatisfy(e -> {
				assertThat(e.getFormattedMessage()).doesNotContain("Segredo", "13000001", "77");
				assertThat(e.getThrowableProxy()).isNull();
			});
		}
		finally {
			logger.detachAppender(appender);
		}
	}

	@Test
	void queryAndCandidateNeverPrintAddressOrCoordinates() {
		assertThat(GeocodingQuery.of("Rua X", "1", "13000001", "Campinas").toString()).doesNotContain("Rua X", "13000001");
		GeocodeCandidate c = geocode("Rua Doutor Alfa Beta Ficticia", "438", null, "Campinas").best();
		assertThat(c.toString()).doesNotContain("ALFA", "-22.88");
	}

	@Test
	void thresholdsAreConfigurable() {
		var strict = new CnefeGeocoder(JdbcClient.create(jdbc.getDataSource()), new GeocodingProperties(0.99, 0, 0, 0, 0,
				0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0));
		// 0,7 com limiar 0,99: o mesmo endereço com erro de digitação deixa de ser MATCHED
		assertThat(strict.geocode(GeocodingQuery.of("Rua Doutor Alfa Betta Ficticia", "438", null, "Campinas")).status())
			.isNotEqualTo(Status.MATCHED);
	}

}
