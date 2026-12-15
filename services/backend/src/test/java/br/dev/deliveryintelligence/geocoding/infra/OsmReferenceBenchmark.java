package br.dev.deliveryintelligence.geocoding.infra;

import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.EnumMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfSystemProperty;

import br.dev.deliveryintelligence.geocoding.GeocodeCandidate;
import br.dev.deliveryintelligence.geocoding.GeocodingQuery;
import br.dev.deliveryintelligence.geocoding.GeocodingResult;
import br.dev.deliveryintelligence.geocoding.Precision;

/**
 * Referência INDEPENDENTE (CTO REVIEW 004, Missão 5): locais públicos (escolas, hospitais, delegacias, órgãos públicos…)
 * com endereço no OpenStreetMap, extraídos do mapa local por scripts fora do repositório. O OSM não é verdade absoluta:
 * a distância medida é a DISCORDÂNCIA entre duas fontes independentes (e o ponto OSM de um polígono é o centro do lote,
 * que pode estar longe da porta). Sob demanda: {@code -Dgeobench=true -Dgeobench.osm=<arquivo.tsv>}; grava
 * target/geocoding-benchmark-osm.md. Dados © colaboradores do OpenStreetMap (ODbL).
 */
@EnabledIfSystemProperty(named = "geobench.osm", matches = ".+")
class OsmReferenceBenchmark {

	static final double SE_LAT = -23.550520;

	static final double SE_LON = -46.633309;

	record Place(String kind, String street, String number, String postcode, String city, double lat, double lon) {
	}

	static final class Stats {

		int total, found, matched, review, ambiguous, notFound, outOfCoverage, numberExact, far150, building, matchedFar150;

		final List<Double> errors = new ArrayList<>();

		final List<Double> buildingErrors = new ArrayList<>();

		final List<Long> latencyMicros = new ArrayList<>();

		final Map<Precision, Integer> precisions = new EnumMap<>(Precision.class);

	}

	@Test
	void run() throws Exception {
		List<Place> places = new ArrayList<>();
		List<String> lines = Files.readAllLines(Path.of(System.getProperty("geobench.osm")));
		for (String line : lines.subList(1, lines.size())) {
			String[] f = line.split("\t", -1);
			places.add(new Place(f[0], f[1], f[2], f[3], f[4], Double.parseDouble(f[5]), Double.parseDouble(f[6])));
		}
		CnefeGeocoder geocoder = new CnefeGeocoder(GeocodingBenchmark.devDatabase(), br.dev.deliveryintelligence.geocoding.GeocodingProperties.defaults());
		Map<String, Stats> byRegion = new LinkedHashMap<>();
		for (String region : List.of("São Paulo — centro expandido (< 8 km da Sé)", "São Paulo — periferia (≥ 8 km da Sé)",
				"Campinas", "Todos — desenvolvimento (linhas pares)", "Todos — avaliação (linhas ímpares)", "Todos")) {
			byRegion.put(region, new Stats());
		}
		int line = 0;
		List<GeocodingBenchmark.Scored> devScored = new ArrayList<>();
		List<GeocodingBenchmark.Scored> evalScored = new ArrayList<>();
		StringBuilder far = new StringBuilder("erro_m\tstatus\tprecisao\tconfianca\tosm_rua\tosm_num\tosm_cep\tcnefe_rua\tcnefe_num\tcnefe_cep\tmotivos\n");
		for (Place p : places) {
			String region = p.city().equals("Campinas") ? "Campinas"
					: CnefeGeocoder.meters(SE_LAT, SE_LON, p.lat(), p.lon()) < 8000
							? "São Paulo — centro expandido (< 8 km da Sé)" : "São Paulo — periferia (≥ 8 km da Sé)";
			long t0 = System.nanoTime();
			GeocodingResult r = geocoder.geocode(GeocodingQuery.of(p.street(), p.number(), p.postcode(), p.city()));
			long micros = (System.nanoTime() - t0) / 1_000;
			String half = line++ % 2 == 0 ? "Todos — desenvolvimento (linhas pares)" : "Todos — avaliação (linhas ímpares)";
			for (Stats s : List.of(byRegion.get(region), byRegion.get(half), byRegion.get("Todos"))) {
				record(s, p, r, micros);
			}
			GeocodeCandidate b = r.best();
			if (b != null && r.status() != GeocodingResult.Status.AMBIGUOUS) {
				(line % 2 == 1 ? devScored : evalScored).add(new GeocodingBenchmark.Scored(b.confidence(),
						CnefeGeocoder.meters(p.lat(), p.lon(), b.latitude(), b.longitude()) > 150));
			}
			if (b != null && CnefeGeocoder.meters(p.lat(), p.lon(), b.latitude(), b.longitude()) > 150) {
				far.append(String.format(Locale.ROOT, "%.0f\t%s\t%s\t%.2f\t%s\t%s\t%s\t%s\t%s\t%s\t%s%n",
						CnefeGeocoder.meters(p.lat(), p.lon(), b.latitude(), b.longitude()), r.status(), b.precision(),
						b.confidence(), p.street(), p.number(), p.postcode(), b.matchedStreet(), b.matchedNumber(), b.cep(),
						b.reasons()));
			}
		}
		StringBuilder out = new StringBuilder("# Referência independente — locais públicos do OpenStreetMap\n\n")
			.append("Gerado em ").append(java.time.LocalDate.now()).append(". ").append(places.size())
			.append(" locais públicos com rua, número e cidade no OSM (SP + Campinas). Erro = distância entre o ponto do ")
			.append("geocodificador e o ponto OSM (**discordância entre fontes**, não erro comprovado). Rural: não há na ")
			.append("área carregada.\n\n")
			.append("| Recorte | Locais | Encontrados | MATCHED | NEEDS_REVIEW | AMBIGUOUS | NOT_FOUND | Número exato | Precisão de imóvel | ")
			.append("Mediana (m) | p95 (m) | Mediana só imóvel (m) | p95 só imóvel (m) | > 150 m (todos) | MATCHED a > 150 m | Latência mediana (ms) | Latência p95 (ms) |\n")
			.append("|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|\n");
		for (var e : byRegion.entrySet()) {
			Stats s = e.getValue();
			long[] lat = s.latencyMicros.stream().mapToLong(Long::longValue).sorted().toArray();
			out.append(String.format(Locale.ROOT,
					"| %s | %d | %s | %s | %s | %s | %s | %s | %s | %.0f | %.0f | %.0f | %.0f | %s | %s | %.1f | %.1f |%n", e.getKey(),
					s.total, pct(s.found, s.total), pct(s.matched, s.total), pct(s.review, s.total), pct(s.ambiguous, s.total),
					pct(s.notFound, s.total), pct(s.numberExact, s.total), pct(s.building, s.total),
					GeocodingBenchmark.percentile(s.errors, 0.5), GeocodingBenchmark.percentile(s.errors, 0.95),
					GeocodingBenchmark.percentile(s.buildingErrors, 0.5),
					GeocodingBenchmark.percentile(s.buildingErrors, 0.95), pct(s.far150, s.found), pct(s.matchedFar150, s.matched),
					lat.length == 0 ? 0 : lat[lat.length / 2] / 1000.0,
					lat.length == 0 ? 0 : lat[(int) Math.ceil(0.95 * lat.length) - 1] / 1000.0));
		}
		Stats all = byRegion.get("Todos");
		out.append("\nPrecisão do melhor candidato (todos): ").append(all.precisions).append(". Fora da cobertura: ")
			.append(all.outOfCoverage).append(".\n");
		out.append(GeocodingBenchmark.sweep("OSM desenvolvimento (discordância > 150 m)", devScored, (places.size() + 1) / 2));
		out.append(GeocodingBenchmark.sweep("OSM avaliação (discordância > 150 m)", evalScored, places.size() / 2));
		Files.writeString(Path.of("target", "geocoding-benchmark-osm.md"), out.toString());
		Files.writeString(Path.of("target", "geocoding-osm-far.tsv"), far.toString());
		System.out.print(out);
	}

	static void record(Stats s, Place p, GeocodingResult r, long micros) {
		s.total++;
		s.latencyMicros.add(micros);
		switch (r.status()) {
			case MATCHED -> s.matched++;
			case NEEDS_REVIEW -> s.review++;
			case AMBIGUOUS -> s.ambiguous++;
			case NOT_FOUND -> s.notFound++;
			case OUT_OF_COVERAGE -> s.outOfCoverage++;
		}
		GeocodeCandidate best = r.best();
		if (best == null) {
			return;
		}
		s.found++;
		s.precisions.merge(best.precision(), 1, Integer::sum);
		Integer wanted = CnefeGeocoder.parseNumber(p.number().replaceAll("[^0-9].*$", ""));
		if (wanted != null && wanted.equals(best.matchedNumber())) {
			s.numberExact++;
		}
		double err = CnefeGeocoder.meters(p.lat(), p.lon(), best.latitude(), best.longitude());
		s.errors.add(err);
		if (best.precision().isBuilding()) {
			s.building++;
			s.buildingErrors.add(err);
		}
		if (err > 150) {
			s.far150++;
			if (r.status() == GeocodingResult.Status.MATCHED) {
				s.matchedFar150++;
			}
		}
	}

	static String pct(int part, int total) {
		return total == 0 ? "—" : String.format(Locale.ROOT, "%.1f%%", 100.0 * part / total);
	}

}
