package br.dev.deliveryintelligence.routing.osrm;

import static org.assertj.core.api.Assertions.assertThat;

import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Random;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;

import br.dev.deliveryintelligence.routing.Coordinate;
import br.dev.deliveryintelligence.routing.RoutePath;
import br.dev.deliveryintelligence.routing.TravelMatrix;

/**
 * Contrato com o OSRM REAL (ciclo 2.2). Só roda com {@code OSRM_URL} definido — o CI não tem o motor nem o mapa.
 * Usa pontos públicos (praças, parques), nunca endereços de pessoas. Grava a latência medida em
 * target/osrm-table-benchmark.md. Pré-requisito: {@code docker compose --profile routing up -d osrm}.
 */
@EnabledIfEnvironmentVariable(named = "OSRM_URL", matches = "https?://.+")
class OsrmContractIT {

	static final Coordinate PRACA_DA_SE = new Coordinate(-23.550520, -46.633309);
	static final Coordinate MASP = new Coordinate(-23.561414, -46.655881);
	static final Coordinate IBIRAPUERA = new Coordinate(-23.587416, -46.657634);
	static final Coordinate CAMPINAS_CENTRO = new Coordinate(-22.905560, -47.060830);

	static final OsrmProperties PROPS = new OsrmProperties(System.getenv("OSRM_URL"), "driving", Duration.ofSeconds(2),
			Duration.ofSeconds(60), 250);

	final OsrmDistanceMatrixAdapter osrm = new OsrmDistanceMatrixAdapter(PROPS);

	final OsrmRoutingAdapter router = new OsrmRoutingAdapter(PROPS);

	/** Oceano Atlântico, ~60 km da costa de São Sebastião: coordenada válida, sem via por perto. */
	static final Coordinate OCEANO = new Coordinate(-24.300000, -45.300000);

	@Test
	void realMatrixIsSquareReachableAndPlausible() {
		TravelMatrix m = osrm.matrix(List.of(PRACA_DA_SE, MASP, IBIRAPUERA, CAMPINAS_CENTRO));
		assertThat(m.size()).isEqualTo(4);
		for (int i = 0; i < 4; i++) {
			assertThat(m.distance(i, i)).isZero();
			for (int j = 0; j < 4; j++) {
				assertThat(m.reachable(i, j)).as("%d→%d", i, j).isTrue();
			}
		}
		// Caminho viário nunca é menor que a geodésica (sanidade; a geodésica NÃO é usada como métrica).
		assertThat(m.distance(0, 1)).isGreaterThanOrEqualTo(Math.round(geodesic(PRACA_DA_SE, MASP) * 0.98));
		// São Paulo → Campinas: ~95 km pelas rodovias, ~1 a 1,5 h sem trânsito.
		assertThat(m.distance(0, 3)).isBetween(80_000L, 120_000L);
		assertThat(m.duration(0, 3)).isBetween(45L * 60, 120L * 60);
		boolean asymmetric = false;
		for (int i = 0; i < 4; i++) {
			for (int j = 0; j < 4; j++) {
				asymmetric |= m.distance(i, j) != m.distance(j, i);
			}
		}
		assertThat(asymmetric).as("mãos de direção tornam a matriz assimétrica").isTrue();
	}

	@Test
	void realRouteHasGeometryAndLegsConsistentWithTheMatrix() {
		var path = router.route(List.of(PRACA_DA_SE, MASP, IBIRAPUERA));
		assertThat(path.legs()).hasSize(2);
		assertThat(path.geometryPolyline6()).isNotBlank();
		long legsSum = path.legs().stream().mapToLong(RoutePath.Leg::distanceMeters).sum();
		assertThat(Math.abs(legsSum - path.distanceMeters())).isLessThanOrEqualTo(2);
		TravelMatrix m = osrm.matrix(List.of(PRACA_DA_SE, MASP));
		// /route e /table usam o mesmo grafo: o primeiro trecho bate com a matriz (tolerância de arredondamento).
		assertThat(Math.abs(path.legs().get(0).distanceMeters() - m.distance(0, 1))).isLessThanOrEqualTo(50);
	}

	@Test
	void validCoordinateFarFromAnyRoadIsFlaggedBySnapDistance() {
		TravelMatrix m = osrm.matrix(List.of(PRACA_DA_SE, OCEANO));
		assertThat(m.snapDistanceMeters()).isNotNull();
		assertThat(m.poorlySnapped(1_000)).containsExactly(1);
	}

	/** Latência do /table com 10, 20, 50, 100 e 200 paradas (+ partida) aleatórias na cidade de São Paulo; mediana de 3. */
	@Test
	void tableLatencyBenchmark() throws Exception {
		Random random = new Random(20261213);
		StringBuilder report = new StringBuilder("# OSRM /table — latência medida (MLD, perfil car)\n\n")
			.append("| Pontos | Elementos | Mediana (ms) | Mín (ms) | Máx (ms) | Inalcançáveis |\n|---|---|---|---|---|---|\n");
		for (int stops : new int[] { 10, 20, 50, 100, 200 }) {
			int n = stops + 1;
			List<Coordinate> points = new ArrayList<>();
			for (int i = 0; i < n; i++) {
				points.add(new Coordinate(-23.68 + random.nextDouble() * 0.23, -46.80 + random.nextDouble() * 0.35));
			}
			long[] ms = new long[3];
			TravelMatrix last = null;
			for (int run = 0; run < 3; run++) {
				long started = System.nanoTime();
				last = osrm.matrix(points);
				ms[run] = (System.nanoTime() - started) / 1_000_000;
			}
			Arrays.sort(ms);
			int unreachable = 0;
			for (int i = 0; i < n; i++) {
				for (int j = 0; j < n; j++) {
					unreachable += last.reachable(i, j) ? 0 : 1;
				}
			}
			assertThat(last.size()).isEqualTo(n);
			report.append("| %d | %d | %d | %d | %d | %d |%n".formatted(n, (long) n * n, ms[1], ms[0], ms[2], unreachable));
		}
		Path out = Path.of("target", "osrm-table-benchmark.md");
		Files.createDirectories(out.getParent());
		Files.writeString(out, report.toString());
		System.out.println(report);
	}

	private static double geodesic(Coordinate a, Coordinate b) {
		double r = 6_371_000;
		double dLat = Math.toRadians(b.lat() - a.lat());
		double dLng = Math.toRadians(b.lng() - a.lng());
		double h = Math.pow(Math.sin(dLat / 2), 2)
				+ Math.cos(Math.toRadians(a.lat())) * Math.cos(Math.toRadians(b.lat())) * Math.pow(Math.sin(dLng / 2), 2);
		return 2 * r * Math.asin(Math.sqrt(h));
	}

}
