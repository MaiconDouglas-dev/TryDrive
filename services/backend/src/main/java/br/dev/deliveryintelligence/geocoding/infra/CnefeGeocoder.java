package br.dev.deliveryintelligence.geocoding.infra;

import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.Optional;
import java.util.Set;

import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Component;

import br.dev.deliveryintelligence.addresses.domain.AddressText;
import br.dev.deliveryintelligence.geocoding.GeocodeCandidate;
import br.dev.deliveryintelligence.geocoding.GeocodingPort;
import br.dev.deliveryintelligence.geocoding.GeocodingQuery;
import br.dev.deliveryintelligence.geocoding.GeocodingResult;
import br.dev.deliveryintelligence.geocoding.Precision;

/**
 * Geocodificador local sobre o CNEFE 2022 (schema {@code geo}, carregado por infrastructure/geocoding/load-cnefe.sh).
 *
 * <ol>
 * <li>Município pela cidade (fora da base ⇒ {@code OUT_OF_COVERAGE}); sem cidade, pelo CEP; sem os dois, toda a base.</li>
 * <li>Logradouro por similaridade de trigramas ({@code pg_trgm}) contra a forma completa ("RUA DOUTOR X") e só o nome
 * ("X"), porque muita gente não digita tipo nem título. CEP igual reforça.</li>
 * <li>Número exato ⇒ ponto do imóvel, com a precisão do nível de geocodificação do IBGE. Número ausente na base ⇒ ponto
 * do número vizinho de mesma paridade, marcado {@code STREET_SEGMENT}, nunca como imóvel. Sem número ⇒ {@code STREET}.</li>
 * <li>Candidatos parecidos em lugares diferentes ⇒ {@code AMBIGUOUS}: quem decide é o usuário.</li>
 * </ol>
 * Nada do endereço consultado é registrado em log.
 */
@Component
class CnefeGeocoder implements GeocodingPort {

	/** Tipos de logradouro do CNEFE: retirados da chave para comparar só o nome. */
	private static final Set<String> STREET_TYPES = Set.of("RUA", "AVENIDA", "ALAMEDA", "TRAVESSA", "ESTRADA", "RODOVIA",
			"PRACA", "LARGO", "VIELA", "BECO", "VIA", "SERVIDAO", "VILA", "CONDOMINIO", "CAMINHO", "RUELA", "PASSAGEM",
			"VIADUTO", "PONTE", "PARQUE", "ACESSO", "LADEIRA", "PATIO", "JARDIM", "ESCADARIA");

	/** Candidatos em lugares diferentes só são "o mesmo" se estiverem a até esta distância. */
	static final double SAME_PLACE_METERS = 50;

	/** Diferença de confiança abaixo da qual dois candidatos em lugares diferentes são ambíguos. */
	static final double AMBIGUITY_MARGIN = 0.10;

	static final double MIN_CONFIDENCE = 0.25;

	/**
	 * Abaixo disto o melhor candidato vira {@code NEEDS_REVIEW}. Escolhido só nas metades de DESENVOLVIMENTO dos
	 * benchmarks (2026-12-15): 0,70 deixa 89,8% como MATCHED no CNEFE com ruído (0,75: 67,0%) com o mesmo falso positivo
	 * (0,1%); no OSM, 75,7% × 59,9% com 4,9% × 4,6%. Resultados nas metades de avaliação em GEOCODING_RESEARCH.md.
	 */
	static final double MATCH_THRESHOLD = 0.70;

	/** Sinais de risco que SEMPRE pedem confirmação, qualquer que seja a confiança. */
	static final Set<String> FORCE_REVIEW = Set.of("HOMONYM_STREETS", "STREET_TYPE_MISMATCH", "FAR_FROM_CEP_AREA");

	/** Candidato com CEP diferente e a mais que isto do endereço mais próximo do CEP informado perde confiança. */
	static final double CEP_AREA_METERS = 1000;

	private final JdbcClient jdbc;

	CnefeGeocoder(JdbcClient jdbc) {
		this.jdbc = jdbc;
	}

	@Override
	public GeocodingResult geocode(GeocodingQuery query) {
		String key = AddressText.streetKey(query.street());
		if (key.isBlank()) {
			return GeocodingResult.of(GeocodingResult.Status.NOT_FOUND);
		}
		String core = core(key);
		String cepDigits = digits(query.cep());
		String cep = cepDigits.length() == 8 ? cepDigits : null;

		List<Integer> municipios = municipios(AddressText.fold(query.city()), cep);
		if (municipios == null) {
			return GeocodingResult.of(GeocodingResult.Status.OUT_OF_COVERAGE);
		}
		if (municipios.isEmpty()) {
			return GeocodingResult.of(GeocodingResult.Status.NOT_FOUND);
		}

		String numberKey = AddressText.numberKey(query.number());
		Integer number = parseNumber(numberKey);
		boolean suffixIgnored = number != null && !numberKey.equals(Integer.toString(number));

		// CEP ausente OU desconhecido na base não ajuda a escolher entre homônimos
		boolean cepUseful = cep != null && Boolean.TRUE.equals(jdbc
			.sql("SELECT EXISTS (SELECT 1 FROM geo.cnefe_building WHERE cep = :cep)")
			.param("cep", cep)
			.query(Boolean.class)
			.single());
		String typedType = typedType(key);
		List<StreetMatch> streets = streets(municipios, key, core, cep);
		long homonyms = streets.stream().filter(StreetMatch::sameName).count();
		List<GeocodeCandidate> candidates = new ArrayList<>();
		for (StreetMatch street : streets) {
			building(street, number, cep, suffixIgnored)
				.map(c -> checkCepArea(c, cep))
				.map(c -> typedType != null && !street.tipo().startsWith(typedType) // "ESTRADA" × "ESTRADA MUNICIPAL"
						? penalize(c, 0.7, "STREET_TYPE_MISMATCH") : c)
				.map(c -> !cepUseful && homonyms >= 2 && street.sameName() ? penalize(c, 0.7, "HOMONYM_STREETS") : c)
				.ifPresent(candidates::add);
		}
		candidates.removeIf(c -> c.confidence() < MIN_CONFIDENCE);
		candidates.sort(Comparator.comparingDouble(GeocodeCandidate::confidence).reversed());
		if (candidates.isEmpty()) {
			return GeocodingResult.of(GeocodingResult.Status.NOT_FOUND);
		}
		List<GeocodeCandidate> top = candidates.subList(0, Math.min(5, candidates.size()));
		GeocodeCandidate best = top.get(0);
		boolean ambiguous = top.stream()
			.skip(1)
			.anyMatch(c -> best.confidence() - c.confidence() <= AMBIGUITY_MARGIN
					&& meters(best.latitude(), best.longitude(), c.latitude(), c.longitude()) > SAME_PLACE_METERS);
		GeocodingResult.Status status = ambiguous ? GeocodingResult.Status.AMBIGUOUS
				: best.confidence() < MATCH_THRESHOLD || best.reasons().stream().anyMatch(FORCE_REVIEW::contains)
						? GeocodingResult.Status.NEEDS_REVIEW : GeocodingResult.Status.MATCHED;
		return new GeocodingResult(status, top);
	}

	/**
	 * Candidato com CEP diferente do informado e longe de qualquer endereço desse CEP: provável homônimo em outro bairro.
	 * Distância ao endereço MAIS PRÓXIMO do CEP (não ao centro: avenidas longas têm um CEP de quilômetros).
	 */
	private GeocodeCandidate checkCepArea(GeocodeCandidate c, String cep) {
		if (cep == null || cep.equals(c.cep())) {
			return c;
		}
		Double nearest = jdbc.sql("""
				SELECT min(ST_Distance(geom, CAST(ST_SetSRID(ST_MakePoint(:lon, :lat), 4326) AS geography)))
				FROM geo.cnefe_building WHERE cep = :cep""")
			.param("lon", c.longitude())
			.param("lat", c.latitude())
			.param("cep", cep)
			.query(Double.class)
			.optional()
			.orElse(null);
		return nearest != null && nearest > CEP_AREA_METERS ? penalize(c, 0.5, "FAR_FROM_CEP_AREA") : c;
	}

	private static GeocodeCandidate penalize(GeocodeCandidate c, double factor, String reason) {
		List<String> reasons = new ArrayList<>(c.reasons());
		reasons.add(reason);
		return new GeocodeCandidate(c.latitude(), c.longitude(), c.precision(),
				Math.round(c.confidence() * factor * 1000) / 1000.0, c.matchedStreet(), c.matchedNumber(), c.cep(),
				c.locality(), reasons);
	}

	/** Tipo de logradouro digitado ("RUA", "AVENIDA"…), se houver. */
	static String typedType(String key) {
		int space = key.indexOf(' ');
		String first = space > 0 ? key.substring(0, space) : key;
		return STREET_TYPES.contains(first) && space > 0 ? first : null;
	}

	// ---------- etapas ----------

	/** null = cidade informada fora da base; vazio = nada a buscar. */
	private List<Integer> municipios(String city, String cep) {
		if (!city.isBlank()) {
			List<Integer> found = jdbc.sql("SELECT municipio FROM geo.coverage_municipality WHERE name_key = :city")
				.param("city", city)
				.query(Integer.class)
				.list();
			return found.isEmpty() ? null : found;
		}
		if (cep != null) {
			List<Integer> byCep = jdbc.sql("""
					SELECT DISTINCT s.municipio FROM geo.cnefe_building b JOIN geo.cnefe_street s ON s.id = b.street_id
					WHERE b.cep = :cep""").param("cep", cep).query(Integer.class).list();
			if (!byCep.isEmpty()) {
				return byCep;
			}
		}
		return jdbc.sql("SELECT municipio FROM geo.coverage_municipality").query(Integer.class).list();
	}

	/** @param sameName nome idêntico ao digitado (sem o tipo): base para detectar homônimos no município */
	record StreetMatch(long id, String fullKey, String tipo, double similarity, boolean cepHit, boolean sameName) {
	}

	/**
	 * Candidatos pelo índice de trigramas do NOME (mais seletivo que a forma completa, onde "RUA DOUTOR" casa com
	 * milhares de ruas). {@code municipio + 0} impede o planejador de varrer o município inteiro: medido em São Paulo,
	 * 23 ms → 4,5 ms por consulta.
	 */
	private List<StreetMatch> streets(List<Integer> municipios, String key, String core, String cep) {
		return jdbc.sql("""
				SELECT s.id, s.full_key, s.tipo, (s.name_key = :core OR s.full_key = :key) AS same_name,
				       CASE WHEN s.full_key = :key OR s.name_key = :core THEN 1.0
				            ELSE greatest(similarity(s.full_key, :key), similarity(s.name_key, :core)) END AS sim,
				       (CAST(:cep AS text) IS NOT NULL AND EXISTS (
				           SELECT 1 FROM geo.cnefe_building b WHERE b.street_id = s.id AND b.cep = :cep)) AS cep_hit
				FROM geo.cnefe_street s
				WHERE s.municipio + 0 IN (:municipios)
				  AND (s.name_key % :core OR s.full_key = :key OR s.name_key = :core)
				ORDER BY sim DESC
				LIMIT 8""")
			.param("key", key)
			.param("core", core)
			.param("cep", cep)
			.param("municipios", municipios)
			.query((rs, i) -> new StreetMatch(rs.getLong("id"), rs.getString("full_key"), rs.getString("tipo"),
					rs.getDouble("sim"), rs.getBoolean("cep_hit"), rs.getBoolean("same_name")))
			.list();
	}

	record BuildingRow(Integer numero, String cep, String localidade, int nvBest, double lat, double lon) {
	}

	private static final String BUILDING_COLUMNS = """
			SELECT numero, cep, localidade, nv_best,
			       ST_Y(CAST(geom AS geometry)) AS lat, ST_X(CAST(geom AS geometry)) AS lon
			FROM geo.cnefe_building""";

	private Optional<GeocodeCandidate> building(StreetMatch street, Integer number, String cep, boolean suffixIgnored) {
		List<String> reasons = new ArrayList<>();
		if (street.similarity() < 1.0) {
			reasons.add("STREET_APPROXIMATE");
		}
		if (suffixIgnored) {
			reasons.add("NUMBER_SUFFIX_IGNORED");
		}
		Optional<BuildingRow> row;
		double numberFactor;
		Precision precision;
		if (number == null) {
			reasons.add("NO_NUMBER");
			// número mediano do logradouro: ponto real de imóvel, mas só representa a rua
			row = jdbc.sql(BUILDING_COLUMNS + """
					 WHERE street_id = :id AND numero IS NOT NULL AND modificador = ''
					ORDER BY numero OFFSET (SELECT count(*) / 2 FROM geo.cnefe_building
					                        WHERE street_id = :id AND numero IS NOT NULL AND modificador = '') LIMIT 1""")
				.param("id", street.id())
				.query(this::mapBuilding)
				.optional();
			numberFactor = 0.4;
			precision = Precision.STREET;
		}
		else {
			row = jdbc.sql(BUILDING_COLUMNS + " WHERE street_id = :id AND numero = :n AND modificador = '' LIMIT 1")
				.param("id", street.id())
				.param("n", number)
				.query(this::mapBuilding)
				.optional();
			numberFactor = 1.0;
			precision = null; // vem do nível do IBGE
			if (row.isEmpty()) {
				reasons.add("NUMBER_NOT_FOUND");
				row = jdbc.sql(BUILDING_COLUMNS + """
						 WHERE street_id = :id AND numero IS NOT NULL AND modificador = '' AND numero % 2 = :parity
						ORDER BY abs(numero - :n) LIMIT 1""")
					.param("id", street.id())
					.param("n", number)
					.param("parity", Math.floorMod(number, 2))
					.query(this::mapBuilding)
					.optional();
				numberFactor = 0.6;
				precision = Precision.STREET_SEGMENT;
			}
		}
		if (row.isEmpty()) {
			return Optional.empty();
		}
		BuildingRow b = row.get();
		if (precision == null) {
			precision = precisionOf(b.nvBest());
		}
		else if (precision == Precision.STREET_SEGMENT || precision == Precision.STREET) {
			// ponto de outro número nunca sobe de precisão; nível ruim do IBGE pode piorar ainda mais
			if (precisionOf(b.nvBest()) == Precision.LOCALITY) {
				precision = Precision.LOCALITY;
			}
		}
		if (b.nvBest() == 3 && precision == Precision.ROOFTOP_ESTIMATED) {
			reasons.add("IBGE_ESTIMATED_COORDINATE");
		}
		double confidence = street.similarity() * numberFactor * precisionFactor(precision);
		if (cep != null) {
			if (cep.equals(b.cep())) {
				confidence += 0.10;
			}
			else {
				confidence *= 0.7;
				reasons.add("CEP_MISMATCH");
			}
		}
		confidence = Math.min(1.0, Math.round(confidence * 1000) / 1000.0);
		return Optional.of(new GeocodeCandidate(b.lat(), b.lon(), precision, confidence, street.fullKey(), b.numero(),
				b.cep(), b.localidade(), reasons));
	}

	private BuildingRow mapBuilding(java.sql.ResultSet rs, int i) throws java.sql.SQLException {
		int n = rs.getInt("numero");
		return new BuildingRow(rs.wasNull() ? null : n, rs.getString("cep"), rs.getString("localidade"),
				rs.getInt("nv_best"), rs.getDouble("lat"), rs.getDouble("lon"));
	}

	// ---------- auxiliares ----------

	static Precision precisionOf(int nv) {
		return switch (nv) {
			case 1, 2 -> Precision.ROOFTOP;
			case 3 -> Precision.ROOFTOP_ESTIMATED;
			case 4 -> Precision.STREET_SEGMENT;
			default -> Precision.LOCALITY;
		};
	}

	static double precisionFactor(Precision p) {
		return switch (p) {
			case ROOFTOP -> 1.0;
			case ROOFTOP_ESTIMATED -> 0.85;
			case STREET_SEGMENT -> 0.6;
			case STREET -> 1.0; // o fator de "sem número" já penaliza
			case LOCALITY -> 0.3;
		};
	}

	/** "RUA DOUTOR X" → "DOUTOR X": o tipo sai, o título fica (similaridade de trigramas tolera a sobra). */
	static String core(String key) {
		int space = key.indexOf(' ');
		if (space > 0 && STREET_TYPES.contains(key.substring(0, space))) {
			return key.substring(space + 1);
		}
		return key;
	}

	static Integer parseNumber(String numberKey) {
		if (numberKey == null || numberKey.isEmpty() || "SN".equals(numberKey)) {
			return null;
		}
		String leading = numberKey.replaceFirst("^([0-9]+).*$", "$1");
		if (leading.isEmpty() || !Character.isDigit(leading.charAt(0))) {
			return null;
		}
		try {
			int n = Integer.parseInt(leading);
			return n == 0 ? null : n;
		}
		catch (NumberFormatException e) {
			return null;
		}
	}

	static String digits(String value) {
		return value == null ? "" : value.replaceAll("[^0-9]", "");
	}

	static double meters(double lat1, double lon1, double lat2, double lon2) {
		double r = 6_371_000;
		double dLat = Math.toRadians(lat2 - lat1);
		double dLon = Math.toRadians(lon2 - lon1);
		double h = Math.pow(Math.sin(dLat / 2), 2)
				+ Math.cos(Math.toRadians(lat1)) * Math.cos(Math.toRadians(lat2)) * Math.pow(Math.sin(dLon / 2), 2);
		return 2 * r * Math.asin(Math.sqrt(h));
	}

}
