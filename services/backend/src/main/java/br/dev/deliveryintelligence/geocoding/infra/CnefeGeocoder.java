package br.dev.deliveryintelligence.geocoding.infra;

import java.time.Instant;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.Set;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.dao.DataAccessException;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Component;

import br.dev.deliveryintelligence.addresses.domain.AddressText;
import br.dev.deliveryintelligence.geocoding.GeocodeCandidate;
import br.dev.deliveryintelligence.geocoding.GeocodingPort;
import br.dev.deliveryintelligence.geocoding.GeocodingProperties;
import br.dev.deliveryintelligence.geocoding.GeocodingQuery;
import br.dev.deliveryintelligence.geocoding.GeocodingResult;
import br.dev.deliveryintelligence.geocoding.GeocodingResult.Provenance;
import br.dev.deliveryintelligence.geocoding.GeocodingResult.Status;
import br.dev.deliveryintelligence.geocoding.Precision;

/**
 * Geocodificador local sobre o CNEFE 2022 (schema {@code geo}, carregado por infrastructure/geocoding/load-cnefe.sh).
 *
 * <ol>
 * <li>Município pela cidade + UF (fora da base ⇒ {@code OUT_OF_COVERAGE}); sem cidade, pelo CEP.</li>
 * <li>Logradouro por trigramas sobre o NOME, ordenado por similaridade + CEP antes do LIMIT (determinístico).</li>
 * <li>Número: exato ⇒ todos os grupos espaciais daquele número (entradas/imóveis distintos viram candidatos
 * distintos); "150A" ⇒ 150 com motivo; "KM 12" ⇒ marco quilométrico; quadra/lote ou sem número ⇒ só a rua.</li>
 * <li>{@code MATCHED} só com precisão de imóvel, número exato, confiança ≥ limiar e nenhum sinal de risco.</li>
 * </ol>
 * Limiar e pesos vêm de {@link GeocodingProperties}. Nada do endereço consultado nem coordenadas vão para log; erro
 * de banco vira {@code UNAVAILABLE} sem a mensagem original (que pode conter parâmetros).
 */
@Component
class CnefeGeocoder implements GeocodingPort {

	private static final Logger log = LoggerFactory.getLogger(CnefeGeocoder.class);

	static final String PROVIDER = "IBGE_CNEFE_2022";

	/** Tipos de logradouro do CNEFE: retirados da chave para comparar só o nome. */
	private static final Set<String> STREET_TYPES = Set.of("RUA", "AVENIDA", "ALAMEDA", "TRAVESSA", "ESTRADA", "RODOVIA",
			"PRACA", "LARGO", "VIELA", "BECO", "VIA", "SERVIDAO", "VILA", "CONDOMINIO", "CAMINHO", "RUELA", "PASSAGEM",
			"VIADUTO", "PONTE", "PARQUE", "ACESSO", "LADEIRA", "PATIO", "JARDIM", "ESCADARIA");

	/** Sinais de risco que SEMPRE pedem confirmação, qualquer que seja a confiança. */
	static final Set<String> FORCE_REVIEW = Set.of("HOMONYM_STREETS", "STREET_TYPE_MISMATCH", "FAR_FROM_CEP_AREA",
			"CEP_MISMATCH", "NUMBER_NOT_FOUND", "IBGE_ESTIMATED_COORDINATE", "DISPERSED_POINTS", "NUMBER_SUFFIX_IGNORED",
			"HOMONYM_RESOLVED_BY_DISTRICT");

	private final JdbcClient jdbc;

	private final GeocodingProperties props;

	private volatile Provenance cachedProvenance;

	private volatile long provenanceAt;

	CnefeGeocoder(JdbcClient jdbc, GeocodingProperties props) {
		this.jdbc = jdbc;
		this.props = props;
	}

	@Override
	public GeocodingResult geocode(GeocodingQuery query) {
		try {
			return doGeocode(query);
		}
		catch (DataAccessException e) {
			// Só a classe: a mensagem do driver pode repetir parâmetros (endereço).
			log.warn("geocoding.unavailable error={}", e.getClass().getSimpleName());
			return GeocodingResult.of(Status.UNAVAILABLE, null);
		}
	}

	private GeocodingResult doGeocode(GeocodingQuery query) {
		Provenance provenance = provenance();
		if (provenance == null) {
			return GeocodingResult.of(Status.NOT_LOADED, null);
		}
		String key = AddressText.streetKey(query.street());
		if (key.isBlank()) {
			return GeocodingResult.of(Status.NOT_FOUND, provenance);
		}
		String core = core(key);
		String cepDigits = digits(query.cep());
		String cep = cepDigits.length() == 8 ? cepDigits : null;
		String state = AddressText.fold(query.state());

		List<Integer> municipios = municipios(AddressText.fold(query.city()), state, cep);
		if (municipios == null) {
			return GeocodingResult.of(Status.OUT_OF_COVERAGE, provenance);
		}
		if (municipios.isEmpty()) {
			return GeocodingResult.of(Status.NOT_FOUND, provenance);
		}

		NumberSpec number = NumberSpec.parse(query.number(), query.complement());
		boolean cepKnown = cep != null && Boolean.TRUE.equals(jdbc
			.sql("SELECT EXISTS (SELECT 1 FROM geo.cnefe_building WHERE cep = :cep)")
			.param("cep", cep)
			.query(Boolean.class)
			.single());
		String district = AddressText.fold(query.district());
		String typedType = typedType(key);
		List<StreetMatch> streets = streets(municipios, key, core, cep);
		long homonyms = streets.stream().filter(StreetMatch::sameName).count();

		List<GeocodeCandidate> candidates = new ArrayList<>();
		for (StreetMatch street : streets) {
			for (GeocodeCandidate c : buildings(street, number, cep, cepKnown)) {
				c = withDistrict(c, district);
				if (cepKnown && !cep.equals(c.cep())) {
					c = checkCepArea(c, cep);
				}
				if (typedType != null && !street.tipo().startsWith(typedType)) { // "ESTRADA" × "ESTRADA MUNICIPAL"
					c = penalize(c, props.typeMismatchFactor(), "STREET_TYPE_MISMATCH");
				}
				boolean districtDecides = !district.isBlank() && !c.reasons().contains("DISTRICT_MISMATCH");
				if (!cepKnown && homonyms >= 2 && street.sameName()) {
					// homônimos sem CEP útil: o bairro pode escolher qual, mas é evidência fraca — pede confirmação
					c = districtDecides ? withReason(c, "HOMONYM_RESOLVED_BY_DISTRICT")
							: penalize(c, props.homonymFactor(), "HOMONYM_STREETS");
				}
				candidates.add(c);
			}
		}
		candidates.removeIf(c -> c.confidence() < props.minConfidence());
		candidates.sort(ORDER);
		if (candidates.isEmpty()) {
			return GeocodingResult.of(Status.NOT_FOUND, provenance);
		}
		List<GeocodeCandidate> top = List.copyOf(candidates.subList(0, Math.min(5, candidates.size())));
		GeocodeCandidate best = top.get(0);
		boolean ambiguous = top.stream()
			.skip(1)
			.anyMatch(c -> best.confidence() - c.confidence() <= props.ambiguityMargin()
					&& meters(best.latitude(), best.longitude(), c.latitude(), c.longitude()) > props.samePlaceMeters());
		Status status;
		if (ambiguous) {
			status = Status.AMBIGUOUS;
		}
		else if (best.confidence() < props.matchThreshold() || !best.precision().isBuilding()
				|| best.reasons().stream().anyMatch(FORCE_REVIEW::contains)) {
			status = Status.NEEDS_REVIEW;
		}
		else {
			status = Status.MATCHED;
		}
		return new GeocodingResult(status, top, provenance);
	}

	/** Confiança, depois precisão, depois identificadores estáveis: mesma entrada ⇒ mesma ordem. */
	static final Comparator<GeocodeCandidate> ORDER = Comparator.comparingDouble(GeocodeCandidate::confidence)
		.reversed()
		.thenComparing(GeocodeCandidate::precision)
		.thenComparing(GeocodeCandidate::matchedStreet)
		.thenComparing(c -> c.matchedNumber() == null ? Integer.MAX_VALUE : c.matchedNumber())
		.thenComparingDouble(GeocodeCandidate::latitude)
		.thenComparingDouble(GeocodeCandidate::longitude);

	// ---------- base e proveniência ----------

	/** Versão da base: municípios + início do hash de cada arquivo carregado. Cache de 60 s. */
	Provenance provenance() {
		long now = System.currentTimeMillis();
		if (cachedProvenance != null && now - provenanceAt < 60_000) {
			return cachedProvenance;
		}
		record Load(int municipio, String sha, Instant at) {
		}
		List<Load> loads = jdbc.sql("""
				SELECT DISTINCT ON (municipio) municipio, sha256, loaded_at FROM geo.cnefe_load
				ORDER BY municipio, loaded_at DESC""")
			.query((rs, i) -> new Load(rs.getInt(1), rs.getString(2), rs.getTimestamp(3).toInstant()))
			.list();
		Provenance p = null;
		if (!loads.isEmpty()) {
			String version = String.join(";",
					loads.stream().map(l -> l.municipio() + ":" + l.sha().substring(0, 12)).toList());
			Instant at = loads.stream().map(Load::at).max(Comparator.naturalOrder()).orElseThrow();
			p = new Provenance(PROVIDER, version, at);
		}
		cachedProvenance = p;
		provenanceAt = now;
		return p;
	}

	/** Esquece a proveniência em cache (testes que recarregam a base). */
	void refreshProvenance() {
		cachedProvenance = null;
	}

	// ---------- etapas ----------

	/** null = cidade/UF fora da base; vazio = nada a buscar. */
	private List<Integer> municipios(String city, String state, String cep) {
		if (!state.isBlank()) {
			Boolean covered = jdbc.sql("SELECT EXISTS (SELECT 1 FROM geo.coverage_municipality WHERE uf = :uf)")
				.param("uf", state)
				.query(Boolean.class)
				.single();
			if (!Boolean.TRUE.equals(covered)) {
				return null;
			}
		}
		if (!city.isBlank()) {
			List<Integer> found = jdbc.sql("""
					SELECT municipio FROM geo.coverage_municipality
					WHERE name_key = :city AND (CAST(:uf AS text) = '' OR uf = :uf) ORDER BY municipio""")
				.param("city", city)
				.param("uf", state)
				.query(Integer.class)
				.list();
			return found.isEmpty() ? null : found;
		}
		if (cep != null) {
			List<Integer> byCep = jdbc.sql("""
					SELECT DISTINCT s.municipio FROM geo.cnefe_building b JOIN geo.cnefe_street s ON s.id = b.street_id
					WHERE b.cep = :cep ORDER BY s.municipio""").param("cep", cep).query(Integer.class).list();
			if (!byCep.isEmpty()) {
				return byCep;
			}
		}
		return jdbc.sql("""
				SELECT municipio FROM geo.coverage_municipality
				WHERE CAST(:uf AS text) = '' OR uf = :uf ORDER BY municipio""")
			.param("uf", state)
			.query(Integer.class)
			.list();
	}

	/** @param sameName nome idêntico ao digitado (sem o tipo): base para detectar homônimos no município */
	record StreetMatch(long id, String fullKey, String tipo, double similarity, boolean cepHit, boolean sameName) {
	}

	/**
	 * Candidatos pelo índice de trigramas do NOME. {@code municipio + 0} impede o planejador de varrer o município
	 * inteiro (23 → 4,5 ms em São Paulo). CEP conta ANTES do LIMIT; desempate pelo id (determinístico).
	 */
	private List<StreetMatch> streets(List<Integer> municipios, String key, String core, String cep) {
		return jdbc.sql("""
				SELECT id, full_key, tipo, same_name, sim, cep_hit FROM (
				  SELECT s.id, s.full_key, s.tipo, (s.name_key = :core OR s.full_key = :key) AS same_name,
				         CASE WHEN s.full_key = :key OR s.name_key = :core THEN 1.0
				              ELSE greatest(similarity(s.full_key, :key), similarity(s.name_key, :core)) END AS sim,
				         (CAST(:cep AS text) IS NOT NULL AND EXISTS (
				             SELECT 1 FROM geo.cnefe_building b WHERE b.street_id = s.id AND b.cep = :cep)) AS cep_hit
				  FROM geo.cnefe_street s
				  WHERE s.municipio + 0 IN (:municipios)
				    AND (s.name_key % :core OR s.full_key = :key OR s.name_key = :core)
				) c
				ORDER BY sim + CASE WHEN cep_hit THEN 0.2 ELSE 0 END DESC, id
				LIMIT 8""")
			.param("key", key)
			.param("core", core)
			.param("cep", cep)
			.param("municipios", municipios)
			.query((rs, i) -> new StreetMatch(rs.getLong("id"), rs.getString("full_key"), rs.getString("tipo"),
					rs.getDouble("sim"), rs.getBoolean("cep_hit"), rs.getBoolean("same_name")))
			.list();
	}

	record BuildingRow(Integer numero, String cep, String localidade, int nvBest, double spread, double lat,
			double lon) {
	}

	private static final String BUILDING_COLUMNS = """
			SELECT numero, cep, localidade, nv_best, spread_m,
			       ST_Y(CAST(geom AS geometry)) AS lat, ST_X(CAST(geom AS geometry)) AS lon
			FROM geo.cnefe_building""";

	/** Número pedido (ou o que der para usar) neste logradouro: pode haver vários grupos espaciais. */
	private List<GeocodeCandidate> buildings(StreetMatch street, NumberSpec number, String cep, boolean cepKnown) {
		List<String> reasons = new ArrayList<>();
		if (street.similarity() < 1.0) {
			reasons.add("STREET_APPROXIMATE");
		}
		reasons.addAll(number.reasons());
		List<BuildingRow> rows;
		double numberFactor;
		Precision forced = null;
		if (number.value() == null) {
			// sem número utilizável: número mediano do logradouro (ponto real, mas representa só a rua)
			rows = jdbc.sql(BUILDING_COLUMNS + """
					 WHERE street_id = :id AND numero IS NOT NULL AND modificador = '' AND cluster = 0
					ORDER BY numero, id OFFSET (SELECT count(*) / 2 FROM geo.cnefe_building
					                            WHERE street_id = :id AND numero IS NOT NULL AND modificador = ''
					                              AND cluster = 0) LIMIT 1""")
				.param("id", street.id())
				.query(this::mapBuilding)
				.list();
			numberFactor = props.noNumberFactor();
			forced = Precision.STREET;
		}
		else {
			String modifier = number.km() ? "KM" : "";
			rows = jdbc.sql(BUILDING_COLUMNS
					+ " WHERE street_id = :id AND numero = :n AND modificador = :m ORDER BY cluster LIMIT 3")
				.param("id", street.id())
				.param("n", number.value())
				.param("m", modifier)
				.query(this::mapBuilding)
				.list();
			numberFactor = 1.0;
			if (rows.isEmpty()) {
				reasons.add("NUMBER_NOT_FOUND");
				rows = jdbc.sql(BUILDING_COLUMNS + """
						 WHERE street_id = :id AND numero IS NOT NULL AND modificador = :m AND numero % 2 = :parity
						   AND cluster = 0
						ORDER BY abs(numero - :n), numero LIMIT 1""")
					.param("id", street.id())
					.param("n", number.value())
					.param("m", modifier)
					.param("parity", Math.floorMod(number.value(), 2))
					.query(this::mapBuilding)
					.list();
				numberFactor = props.numberNotFoundFactor();
				forced = Precision.STREET_SEGMENT;
			}
		}
		List<GeocodeCandidate> out = new ArrayList<>();
		for (BuildingRow b : rows) {
			List<String> r = new ArrayList<>(reasons);
			Precision precision = precisionOf(b.nvBest());
			if (forced != null && !(forced == Precision.STREET_SEGMENT && precision == Precision.LOCALITY)) {
				precision = forced; // ponto de outro número nunca sobe de precisão
			}
			if (b.nvBest() == 3 && precision == Precision.ROOFTOP_ESTIMATED) {
				r.add("IBGE_ESTIMATED_COORDINATE");
			}
			if (b.spread() > props.dispersedMeters()) {
				r.add("DISPERSED_POINTS");
			}
			double confidence = street.similarity() * numberFactor * precisionFactor(precision);
			if (cep != null) {
				if (cep.equals(b.cep())) {
					confidence += props.cepBonus();
				}
				else if (cepKnown) {
					confidence *= props.cepMismatchFactor();
					r.add("CEP_MISMATCH");
				}
				else {
					r.add("CEP_NOT_IN_BASE"); // provável digitação: não pune nem força revisão
				}
			}
			confidence = Math.min(1.0, Math.round(confidence * 1000) / 1000.0);
			out.add(new GeocodeCandidate(b.lat(), b.lon(), precision, confidence, street.fullKey(), b.numero(), b.cep(),
					b.localidade(), r, PROVIDER));
		}
		return out;
	}

	private BuildingRow mapBuilding(java.sql.ResultSet rs, int i) throws java.sql.SQLException {
		int n = rs.getInt("numero");
		return new BuildingRow(rs.wasNull() ? null : n, rs.getString("cep"), rs.getString("localidade"),
				rs.getInt("nv_best"), rs.getDouble("spread_m"), rs.getDouble("lat"), rs.getDouble("lon"));
	}

	/** Bairro informado igual à localidade do IBGE: pequeno bônus; diferente: só o motivo (nomes variam muito). */
	private GeocodeCandidate withDistrict(GeocodeCandidate c, String district) {
		if (district.isBlank() || c.locality() == null) {
			return c;
		}
		String locality = AddressText.fold(c.locality());
		if (!locality.isEmpty()
				&& (locality.equals(district) || locality.contains(district) || district.contains(locality))) {
			return new GeocodeCandidate(c.latitude(), c.longitude(), c.precision(),
					Math.min(1.0, Math.round((c.confidence() + props.districtBonus()) * 1000) / 1000.0),
					c.matchedStreet(), c.matchedNumber(), c.cep(), c.locality(), c.reasons(), c.provider());
		}
		List<String> reasons = new ArrayList<>(c.reasons());
		reasons.add("DISTRICT_MISMATCH");
		return new GeocodeCandidate(c.latitude(), c.longitude(), c.precision(), c.confidence(), c.matchedStreet(),
				c.matchedNumber(), c.cep(), c.locality(), reasons, c.provider());
	}

	/**
	 * Candidato com CEP diferente do informado e longe de qualquer endereço desse CEP: provável homônimo em outro bairro.
	 * Distância ao endereço MAIS PRÓXIMO do CEP (não ao centro: avenidas longas têm um CEP de quilômetros).
	 */
	private GeocodeCandidate checkCepArea(GeocodeCandidate c, String cep) {
		Double nearest = jdbc.sql("""
				SELECT min(ST_Distance(geom, CAST(ST_SetSRID(ST_MakePoint(:lon, :lat), 4326) AS geography)))
				FROM geo.cnefe_building WHERE cep = :cep""")
			.param("lon", c.longitude())
			.param("lat", c.latitude())
			.param("cep", cep)
			.query(Double.class)
			.optional()
			.orElse(null);
		return nearest != null && nearest > props.cepAreaMeters()
				? penalize(c, props.farFromCepFactor(), "FAR_FROM_CEP_AREA") : c;
	}

	private static GeocodeCandidate withReason(GeocodeCandidate c, String reason) {
		List<String> reasons = new ArrayList<>(c.reasons());
		reasons.add(reason);
		return new GeocodeCandidate(c.latitude(), c.longitude(), c.precision(), c.confidence(), c.matchedStreet(),
				c.matchedNumber(), c.cep(), c.locality(), reasons, c.provider());
	}

	private static GeocodeCandidate penalize(GeocodeCandidate c, double factor, String reason) {
		List<String> reasons = new ArrayList<>(c.reasons());
		reasons.add(reason);
		return new GeocodeCandidate(c.latitude(), c.longitude(), c.precision(),
				Math.round(c.confidence() * factor * 1000) / 1000.0, c.matchedStreet(), c.matchedNumber(), c.cep(),
				c.locality(), reasons, c.provider());
	}

	// ---------- números ----------

	/**
	 * Número interpretado. {@code value} null = sem número utilizável (SN, quadra/lote, vazio).
	 * @param km número é marco quilométrico ("KM 12", ou complemento começando com KM)
	 */
	record NumberSpec(Integer value, boolean km, List<String> reasons) {

		static NumberSpec parse(String number, String complement) {
			String n = AddressText.fold(number);
			String comp = AddressText.fold(complement);
			if (n.isEmpty() || n.equals("SN") || n.equals("S N")) {
				return new NumberSpec(null, false, List.of("NO_NUMBER"));
			}
			if (n.matches("^(QD|QUADRA|LT|LOTE)\\b.*") || n.matches(".*\\b(QD|QUADRA)\\b.*\\b(LT|LOTE)\\b.*")) {
				return new NumberSpec(null, false, List.of("LOT_BLOCK_ADDRESS"));
			}
			boolean km = n.startsWith("KM") || comp.matches("^KM\\b.*");
			String afterKm = n.replaceFirst("^KM\\s*", "");
			String digits = afterKm.replaceFirst("^([0-9]+).*$", "$1");
			if (digits.isEmpty() || !Character.isDigit(digits.charAt(0))) {
				return new NumberSpec(null, false, List.of("NO_NUMBER"));
			}
			int value;
			try {
				value = Integer.parseInt(digits);
			}
			catch (NumberFormatException e) {
				return new NumberSpec(null, false, List.of("NO_NUMBER"));
			}
			if (value == 0) {
				return new NumberSpec(null, false, List.of("NO_NUMBER"));
			}
			String rest = afterKm.substring(digits.length()).replace(" ", "");
			List<String> reasons = new ArrayList<>();
			if (km) {
				reasons.add("KILOMETER_MARK");
			}
			if (!rest.isEmpty() && !km) {
				reasons.add("NUMBER_SUFFIX_IGNORED"); // 150A, 150B: a base só tem 150; pede confirmação
			}
			return new NumberSpec(value, km, List.copyOf(reasons));
		}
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

	double precisionFactor(Precision p) {
		return switch (p) {
			case ROOFTOP -> 1.0;
			case ROOFTOP_ESTIMATED -> props.estimatedFactor();
			case STREET_SEGMENT -> props.streetSegmentFactor();
			case STREET -> 1.0; // o fator de "sem número" já penaliza
			case LOCALITY -> props.localityFactor();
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

	/** Tipo de logradouro digitado ("RUA", "AVENIDA"…), se houver. */
	static String typedType(String key) {
		int space = key.indexOf(' ');
		String first = space > 0 ? key.substring(0, space) : key;
		return STREET_TYPES.contains(first) && space > 0 ? first : null;
	}

	/** Número inteiro do texto (benchmarks). */
	static Integer parseNumber(String number) {
		return NumberSpec.parse(number, null).value();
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
