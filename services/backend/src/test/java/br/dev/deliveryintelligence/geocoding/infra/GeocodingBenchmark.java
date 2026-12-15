package br.dev.deliveryintelligence.geocoding.infra;

import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Random;
import java.util.function.BiFunction;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfSystemProperty;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.jdbc.datasource.SingleConnectionDataSource;

import br.dev.deliveryintelligence.geocoding.GeocodeCandidate;
import br.dev.deliveryintelligence.geocoding.GeocodingQuery;
import br.dev.deliveryintelligence.geocoding.GeocodingResult;

/**
 * Benchmark de CORRESPONDÊNCIA (CTO REVIEW 004, Missão 5): sorteia números da própria base CNEFE carregada no Postgres
 * de desenvolvimento, aplica ruído de digitação e mede se o geocodificador volta ao mesmo número. Mede normalização e
 * busca, NÃO a precisão geográfica da base (a "verdade" é a própria base). Conjuntos disjuntos: desenvolvimento
 * ({@code id} par) e avaliação ({@code id} ímpar). Sob demanda: {@code -Dgeobench=true}; grava
 * target/geocoding-benchmark-cnefe.md. Usa só dados públicos do IBGE.
 */
@EnabledIfSystemProperty(named = "geobench", matches = "true")
class GeocodingBenchmark {

	static final int SAMPLE = Integer.getInteger("geobench.sample", 1000);

	record Truth(long id, String tipo, String titulo, String nome, int numero, String cep, String city, double lat,
			double lon, String fullKey) {
	}

	static JdbcClient devDatabase() {
		// Uma conexão reaproveitada (como o pool faz na aplicação). DriverManagerDataSource abriria uma conexão por
		// consulta e mediria o custo de conectar, não o de geocodificar (1ª medição: ~120 ms por endereço).
		var ds = new SingleConnectionDataSource(
				System.getProperty("geobench.url", "jdbc:postgresql://127.0.0.1:5433/delivery_intelligence"),
				System.getProperty("geobench.user", "di_app"),
				System.getProperty("geobench.password", "change-me-local-only"), true);
		return JdbcClient.create(ds);
	}

	@Test
	void run() throws Exception {
		JdbcClient jdbc = devDatabase();
		CnefeGeocoder geocoder = new CnefeGeocoder(jdbc, br.dev.deliveryintelligence.geocoding.GeocodingProperties.defaults());

		Map<String, BiFunction<Truth, Random, GeocodingQuery>> variants = new LinkedHashMap<>();
		variants.put("LIMPO", (t, r) -> GeocodingQuery.of(clean(t), Integer.toString(t.numero()), t.cep(), t.city()));
		variants.put("ABREVIADO",
				(t, r) -> GeocodingQuery.of(abbreviated(t), Integer.toString(t.numero()), t.cep(), t.city()));
		variants.put("SEM_CEP", (t, r) -> GeocodingQuery.of(clean(t), Integer.toString(t.numero()), null, t.city()));
		variants.put("SEM_TIPO_TITULO",
				(t, r) -> GeocodingQuery.of(title(t.nome()), Integer.toString(t.numero()), null, t.city()));
		variants.put("ERRO_DIGITACAO",
				(t, r) -> GeocodingQuery.of(typo(clean(t), r), Integer.toString(t.numero()), null, t.city()));
		variants.put("CEP_ERRADO",
				(t, r) -> GeocodingQuery.of(clean(t), Integer.toString(t.numero()), wrongCep(t.cep()), t.city()));

		StringBuilder out = new StringBuilder("# Benchmark de correspondência — CNEFE (amostra da própria base)\n\n")
			.append("Gerado em ")
			.append(java.time.LocalDate.now())
			.append(". Amostra por conjunto: ")
			.append(SAMPLE)
			.append(" números com coordenada de imóvel (NV 1–2). Acerto = mesmo logradouro e mesmo número.\n")
			.append("**Mede normalização e busca, não precisão geográfica.** Falso positivo = status MATCHED com ponto a mais de 50 m do verdadeiro.\n\n")
			.append("| Conjunto | Variante | Encontrados | Logradouro certo | Número certo | Erro mediana (m) | Erro p95 (m) | MATCHED | NEEDS_REVIEW | AMBIGUOUS | Falsos positivos | Latência mediana (ms) | Latência p95 (ms) |\n")
			.append("|---|---|---|---|---|---|---|---|---|---|---|---|---|\n");
		StringBuilder sweeps = new StringBuilder();
		for (int split : new int[] { 0, 1 }) {
			List<Truth> sample = sample(jdbc, split);
			List<Scored> scored = new ArrayList<>();
			int queries = 0;
			for (var v : variants.entrySet()) {
				Random random = new Random(42 + split);
				int found = 0, streetOk = 0, numberOk = 0, matched = 0, review = 0, ambiguous = 0, falsePositive = 0;
				List<Double> errors = new ArrayList<>();
				long[] latency = new long[sample.size()];
				queries += sample.size();
				for (int i = 0; i < sample.size(); i++) {
					Truth t = sample.get(i);
					GeocodingQuery q = v.getValue().apply(t, random);
					long t0 = System.nanoTime();
					GeocodingResult r = geocoder.geocode(q);
					latency[i] = (System.nanoTime() - t0) / 1_000;
					GeocodeCandidate best = r.best();
					if (best == null) {
						continue;
					}
					found++;
					boolean sameStreet = best.matchedStreet().equals(t.fullKey());
					if (r.status() != GeocodingResult.Status.AMBIGUOUS) {
						scored.add(new Scored(best.confidence(),
								CnefeGeocoder.meters(t.lat(), t.lon(), best.latitude(), best.longitude()) > 50));
					}
					streetOk += sameStreet ? 1 : 0;
					numberOk += sameStreet && Integer.valueOf(t.numero()).equals(best.matchedNumber()) ? 1 : 0;
					double err = CnefeGeocoder.meters(t.lat(), t.lon(), best.latitude(), best.longitude());
					errors.add(err);
					if (r.status() == GeocodingResult.Status.MATCHED) {
						matched++;
						falsePositive += err > 50 ? 1 : 0;
					}
					ambiguous += r.status() == GeocodingResult.Status.AMBIGUOUS ? 1 : 0;
					review += r.status() == GeocodingResult.Status.NEEDS_REVIEW ? 1 : 0;
				}
				Arrays.sort(latency);
				out.append(String.format(Locale.ROOT,
						"| %s | %s | %s | %s | %s | %.1f | %.1f | %s | %s | %s | %s | %.1f | %.1f |%n",
						split == 0 ? "desenvolvimento" : "avaliação", v.getKey(), pct(found, sample.size()),
						pct(streetOk, sample.size()), pct(numberOk, sample.size()), percentile(errors, 0.5),
						percentile(errors, 0.95), pct(matched, sample.size()), pct(review, sample.size()), pct(ambiguous, sample.size()),
						pct(falsePositive, sample.size()), latency[latency.length / 2] / 1000.0,
						latency[(int) Math.ceil(0.95 * latency.length) - 1] / 1000.0));
				System.out.print(out.substring(out.lastIndexOf("\n|", out.length() - 2) + 1));
			}
			sweeps.append(sweep((split == 0 ? "desenvolvimento" : "avaliação") + ", todas as variantes (erro > 50 m)", scored,
					queries));
		}
		out.append(sweeps);
		Files.writeString(Path.of("target", "geocoding-benchmark-cnefe.md"), out.toString());
	}

	/** Resultado não ambíguo com candidato: confiança do melhor e se ele está errado. */
	record Scored(double confidence, boolean wrong) {
	}

	static final double[] THRESHOLDS = { 0.40, 0.50, 0.60, 0.65, 0.70, 0.75, 0.80 };

	/** Para cada limiar: % que sairia MATCHED e % de errados entre esses (falso positivo). */
	static String sweep(String title, List<Scored> scored, int total) {
		StringBuilder b = new StringBuilder("\n#### Varredura de limiar — ").append(title)
			.append("\n\n| Limiar | Sairia MATCHED | Falso positivo entre MATCHED |\n|---|---|---|\n");
		for (double t : THRESHOLDS) {
			long matched = scored.stream().filter(s -> s.confidence() >= t).count();
			long wrong = scored.stream().filter(s -> s.confidence() >= t && s.wrong()).count();
			b.append(String.format(Locale.ROOT, "| %.2f | %s | %s |%n", t, pct((int) matched, total),
					matched == 0 ? "—" : pct((int) wrong, (int) matched)));
		}
		return b.toString();
	}

	static List<Truth> sample(JdbcClient jdbc, int split) {
		return jdbc.sql("""
				SELECT b.id, s.tipo, s.titulo, s.nome, b.numero, b.cep, c.name_key AS city,
				       ST_Y(CAST(b.geom AS geometry)) AS lat, ST_X(CAST(b.geom AS geometry)) AS lon, s.full_key
				FROM geo.cnefe_building b
				JOIN geo.cnefe_street s ON s.id = b.street_id
				JOIN geo.coverage_municipality c ON c.municipio = s.municipio
				WHERE b.nv_best IN (1, 2) AND b.numero IS NOT NULL AND b.modificador = '' AND b.id % 2 = :split
				ORDER BY md5(CAST(b.id AS text) || 'seed-2026-12-15') LIMIT :n""")
			.param("split", split)
			.param("n", SAMPLE)
			.query((rs, i) -> new Truth(rs.getLong("id"), rs.getString("tipo"), rs.getString("titulo"),
					rs.getString("nome"), rs.getInt("numero"), rs.getString("cep"), title(rs.getString("city")),
					rs.getDouble("lat"), rs.getDouble("lon"), rs.getString("full_key")))
			.list();
	}

	// ---------- ruído ----------

	static final Map<String, String> TYPE_ABBR = Map.of("RUA", "R.", "AVENIDA", "Av.", "TRAVESSA", "Tv.", "ALAMEDA",
			"Al.", "ESTRADA", "Estr.", "PRACA", "Pça.", "RODOVIA", "Rod.");

	static final Map<String, String> TITLE_ABBR = Map.of("DOUTOR", "Dr.", "PROFESSOR", "Prof.", "SANTA", "Sta.", "SANTO",
			"Sto.", "GENERAL", "Gal.", "CORONEL", "Cel.", "PADRE", "Pe.");

	static String clean(Truth t) {
		return title(String.join(" ", t.tipo(), t.titulo(), t.nome()).trim().replaceAll(" +", " "));
	}

	static String abbreviated(Truth t) {
		String tipo = TYPE_ABBR.getOrDefault(t.tipo(), title(t.tipo()));
		String titulo = TITLE_ABBR.getOrDefault(t.titulo(), title(t.titulo()));
		return (tipo + " " + titulo + " " + title(t.nome())).trim().replaceAll(" +", " ");
	}

	/** Troca duas letras vizinhas numa palavra de 5+ letras do nome. */
	static String typo(String street, Random r) {
		String[] words = street.split(" ");
		List<Integer> candidates = new ArrayList<>();
		for (int i = 1; i < words.length; i++) {
			if (words[i].length() >= 5) {
				candidates.add(i);
			}
		}
		if (candidates.isEmpty()) {
			return street;
		}
		int w = candidates.get(r.nextInt(candidates.size()));
		char[] c = words[w].toCharArray();
		int p = 1 + r.nextInt(c.length - 2);
		char tmp = c[p];
		c[p] = c[p + 1];
		c[p + 1] = tmp;
		words[w] = new String(c);
		return String.join(" ", words);
	}

	static String wrongCep(String cep) {
		if (cep == null || cep.length() != 8) {
			return cep;
		}
		int suffix = (Integer.parseInt(cep.substring(5)) + 500) % 1000;
		return cep.substring(0, 5) + String.format("%03d", suffix);
	}

	static String title(String s) {
		if (s == null || s.isBlank()) {
			return "";
		}
		StringBuilder b = new StringBuilder();
		for (String w : s.toLowerCase(Locale.ROOT).split(" ")) {
			if (!w.isEmpty()) {
				b.append(b.isEmpty() ? "" : " ").append(Character.toUpperCase(w.charAt(0))).append(w.substring(1));
			}
		}
		return b.toString();
	}

	static String pct(int part, int total) {
		return String.format(Locale.ROOT, "%.1f%%", 100.0 * part / total);
	}

	static double percentile(List<Double> values, double q) {
		if (values.isEmpty()) {
			return Double.NaN;
		}
		List<Double> sorted = new ArrayList<>(values);
		sorted.sort(null);
		return sorted.get((int) Math.ceil(q * sorted.size()) - 1);
	}

}
