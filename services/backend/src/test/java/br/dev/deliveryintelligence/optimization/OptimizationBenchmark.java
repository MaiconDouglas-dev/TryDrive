package br.dev.deliveryintelligence.optimization;

import static org.assertj.core.api.Assertions.assertThat;

import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.lang.management.ManagementFactory;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Locale;
import java.util.Random;
import java.util.concurrent.atomic.AtomicLong;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfSystemProperty;

import br.dev.deliveryintelligence.routing.Coordinate;
import br.dev.deliveryintelligence.routing.TravelMatrix;

/**
 * US-605 / CTO REVIEW 003: benchmark reproduzível (sementes fixas) do OR-Tools contra ORIGINAL_ORDER e
 * NEAREST_NEIGHBOR, com matrizes sintéticas e do OSRM real. Roda só sob demanda:
 * {@code ./mvnw test -Dtest=OptimizationBenchmark -Dbenchmark=true [-DOSRM_URL=http://127.0.0.1:5000]}.
 * Grava target/optimization-benchmark.md. Nada aqui é estimado: tudo é medido nesta execução.
 */
@EnabledIfSystemProperty(named = "benchmark", matches = "true")
class OptimizationBenchmark {

	static final int[] SIZES = { 10, 20, 50, 100, 200 };

	static final int REPETITIONS = Integer.getInteger("benchmark.repetitions", 3);

	static final SolverLimits LIMITS = SolverLimits.defaults();

	enum Scenario {

		CONCENTRADO, DISPERSO, JANELAS_CONFLITANTES, INALCANCAVEIS

	}

	record Run(String source, Scenario scenario, Objective objective, int stops) {
	}

	@Test
	void run() throws Exception {
		String osrmUrl = System.getProperty("OSRM_URL", System.getenv("OSRM_URL"));
		List<Run> runs = new ArrayList<>();
		for (int n : SIZES) {
			runs.add(new Run("sintética", Scenario.CONCENTRADO, Objective.DURATION, n));
			runs.add(new Run("sintética", Scenario.DISPERSO, Objective.DURATION, n));
			runs.add(new Run("sintética", Scenario.DISPERSO, Objective.DISTANCE, n));
			runs.add(new Run("sintética", Scenario.JANELAS_CONFLITANTES, Objective.DURATION, n));
			runs.add(new Run("sintética", Scenario.INALCANCAVEIS, Objective.DISTANCE, n));
			if (osrmUrl != null) {
				runs.add(new Run("OSRM", Scenario.CONCENTRADO, Objective.DURATION, n));
				runs.add(new Run("OSRM", Scenario.DISPERSO, Objective.DURATION, n));
				runs.add(new Run("OSRM", Scenario.DISPERSO, Objective.DISTANCE, n));
				runs.add(new Run("OSRM", Scenario.JANELAS_CONFLITANTES, Objective.DURATION, n));
			}
		}
		var osrm = osrmUrl == null ? null
				: new br.dev.deliveryintelligence.routing.osrm.OsrmTestAccess(osrmUrl).matrixPort();
		StringBuilder report = new StringBuilder();
		report.append("# Benchmark de otimização — OR-Tools × baselines\n\n");
		report.append("Gerado por `OptimizationBenchmark` em ").append(java.time.LocalDate.now())
			.append(". Máquina: ").append(System.getProperty("os.name")).append(' ').append(System.getProperty("os.arch"))
			.append(", ").append(Runtime.getRuntime().availableProcessors()).append(" CPUs, Java ")
			.append(System.getProperty("java.version")).append(". OR-Tools 9.15.6755, GLS com limite de tempo por tamanho (")
			.append("2 s ≤ 20, 5 s ≤ 50, 10 s ≤ 100, 20 s > 100). ").append(REPETITIONS)
			.append(" repetições por linha (mesma matriz); p95 com ").append(REPETITIONS).append(" amostras ≈ máximo.\n\n");
		report.append("| Fonte | Cenário | Objetivo | Paradas | Escolhida | Qualidade | Distância (km) | Duração total (min) | Desloc. (min) | Atend. (min) | Espera (min) | Atraso pref. (min) | Viol. obrig./pref. | Ganho × original | Ganho × vizinho | Solver mediana (ms) | Solver p95 (ms) | Heap pico Δ (MB) | RSS pico Δ (MB) | Nativo ≈ (MB) |\n");
		report.append("|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|\n");
		RouteOptimizer optimizer = new RouteOptimizer();
		for (Run run : runs) {
			OptimizationProblem problem = problem(run, osrm);
			long[] solveMs = new long[REPETITIONS];
			long[] heapPeak = new long[REPETITIONS];
			long[] rssPeak = new long[REPETITIONS];
			OptimizationResult last = null;
			for (int rep = 0; rep < REPETITIONS; rep++) {
				System.gc();
				long heapBase = usedHeap();
				long rssBase = rssBytes();
				AtomicLong heapMax = new AtomicLong(heapBase);
				AtomicLong rssMax = new AtomicLong(rssBase);
				Thread sampler = Thread.ofPlatform().daemon().start(() -> {
					while (!Thread.currentThread().isInterrupted()) {
						heapMax.accumulateAndGet(usedHeap(), Math::max);
						rssMax.accumulateAndGet(rssBytes(), Math::max);
						try {
							Thread.sleep(50);
						}
						catch (InterruptedException e) {
							return;
						}
					}
				});
				last = optimizer.optimize(problem, run.objective(), LIMITS);
				sampler.interrupt();
				sampler.join();
				solveMs[rep] = last.candidates().get(2).solveMillis();
				heapPeak[rep] = heapMax.get() - heapBase;
				rssPeak[rep] = rssMax.get() - rssBase;
			}
			RouteEvaluation e = last.evaluation();
			long heapMb = median(heapPeak) / 1_048_576;
			long rssMb = median(rssPeak) / 1_048_576;
			report.append(String.format(Locale.ROOT,
					"| %s | %s | %s | %d | %s | %s | %.1f | %.1f | %.1f | %.1f | %.1f | %.1f | %d / %d | %s | %s | %d | %d | %d | %d | %d |%n",
					run.source(), run.scenario(), run.objective(), run.stops(), last.chosenStrategy(), last.quality(),
					e.distanceM() / 1000.0, e.totalDurationS() / 60.0, e.travelS() / 60.0, e.serviceS() / 60.0,
					e.waitS() / 60.0, e.lateS() / 60.0, e.hardViolations().size(), e.softViolations().size(),
					pct(last.gainOverOriginalPct()), pct(last.gainOverNearestNeighborPct()), median(solveMs),
					percentile95(solveMs), heapMb, rssMb, Math.max(0, rssMb - heapMb)));
			System.out.println(report.substring(report.lastIndexOf("\n|", report.length() - 2) + 1));
			assertThat(last.evaluation()).isNotNull();
		}
		Path out = Path.of("target", "optimization-benchmark.md");
		Files.createDirectories(out.getParent());
		Files.writeString(out, report.toString());
	}

	// ---------- cenários ----------

	static OptimizationProblem problem(Run run, br.dev.deliveryintelligence.routing.DistanceMatrixPort osrm) {
		long seed = 1000L * run.stops() + run.scenario().ordinal();
		Random random = new Random(seed);
		int n = run.stops();
		TravelMatrix matrix = run.source().equals("OSRM") ? osrmMatrix(run.scenario(), n, random, osrm)
				: syntheticMatrix(run.scenario(), n, random);
		List<Visit> visits = new ArrayList<>();
		for (int i = 0; i < n; i++) {
			int service = 60 + random.nextInt(241); // 1 a 5 min por parada
			Integer start = null;
			Integer end = null;
			boolean hard = true;
			if (run.scenario() == Scenario.JANELAS_CONFLITANTES) {
				int kind = random.nextInt(10);
				if (kind < 2) { // 20%: preferências estreitas, muitas no mesmo horário e longe entre si (conflitantes)
					start = 1800 * random.nextInt(4);
					end = start + 1800;
					hard = false;
				}
				else if (kind < 3) { // 10%: obrigatórias largas (cabem)
					start = 0;
					end = 6 * 3600 + random.nextInt(4 * 3600);
				}
			}
			visits.add(new Visit("S" + i, service, start, end, null, false, hard));
		}
		List<String> current = visits.stream().map(Visit::id).toList(); // ordem "como veio da lista"
		return new OptimizationProblem(matrix, visits, EndMode.RETURN_TO_START, current);
	}

	static TravelMatrix syntheticMatrix(Scenario scenario, int n, Random random) {
		int extent = scenario == Scenario.CONCENTRADO ? 2_000 : 20_000; // metros
		int nodes = n + 1;
		int[][] xy = new int[nodes][2];
		for (int i = 0; i < nodes; i++) {
			xy[i][0] = random.nextInt(extent);
			xy[i][1] = random.nextInt(extent);
		}
		long[][] d = new long[nodes][nodes];
		long[][] t = new long[nodes][nodes];
		for (int i = 0; i < nodes; i++) {
			for (int j = 0; j < nodes; j++) {
				if (i != j) {
					long manhattan = Math.abs(xy[i][0] - xy[j][0]) + Math.abs(xy[i][1] - xy[j][1]);
					d[i][j] = Math.round(manhattan * (1.0 + random.nextDouble() * 0.4));
					t[i][j] = Math.round(d[i][j] / ((15 + random.nextInt(31)) / 3.6));
				}
			}
		}
		if (scenario == Scenario.INALCANCAVEIS) {
			for (int k = 0; k < nodes * nodes * 3 / 100; k++) { // ~3% dos trechos sem caminho
				int i = 1 + random.nextInt(n);
				int j = 1 + random.nextInt(n);
				if (i != j) {
					d[i][j] = TravelMatrix.UNREACHABLE;
					t[i][j] = TravelMatrix.UNREACHABLE;
				}
			}
		}
		return new TravelMatrix(d, t, "synthetic", true);
	}

	static TravelMatrix osrmMatrix(Scenario scenario, int n, Random random,
			br.dev.deliveryintelligence.routing.DistanceMatrixPort osrm) {
		List<Coordinate> points = new ArrayList<>();
		if (scenario == Scenario.CONCENTRADO) { // ~3 km x 3 km em Pinheiros
			points.add(new Coordinate(-23.566, -46.692));
			for (int i = 0; i < n; i++) {
				points.add(new Coordinate(-23.580 + random.nextDouble() * 0.027, -46.706 + random.nextDouble() * 0.029));
			}
		}
		else { // cidade de São Paulo, partida na Sé
			points.add(new Coordinate(-23.550520, -46.633309));
			for (int i = 0; i < n; i++) {
				points.add(new Coordinate(-23.68 + random.nextDouble() * 0.23, -46.80 + random.nextDouble() * 0.35));
			}
		}
		return osrm.matrix(points);
	}

	// ---------- medição ----------

	static long usedHeap() {
		return ManagementFactory.getMemoryMXBean().getHeapMemoryUsage().getUsed();
	}

	/** RSS do processo (heap + nativo + JIT), via {@code ps}: funciona em macOS e Linux. */
	static long rssBytes() {
		try {
			Process p = new ProcessBuilder("ps", "-o", "rss=", "-p", Long.toString(ProcessHandle.current().pid())).start();
			try (var reader = new BufferedReader(new InputStreamReader(p.getInputStream()))) {
				String line = reader.readLine();
				return line == null ? 0 : Long.parseLong(line.trim()) * 1024;
			}
		}
		catch (Exception e) {
			return 0;
		}
	}

	static long median(long[] values) {
		long[] copy = values.clone();
		Arrays.sort(copy);
		return copy[copy.length / 2];
	}

	static long percentile95(long[] values) {
		long[] copy = values.clone();
		Arrays.sort(copy);
		return copy[(int) Math.ceil(0.95 * copy.length) - 1];
	}

	static String pct(Double value) {
		return value == null ? "—" : String.format(Locale.ROOT, "%.1f%%", value);
	}

}
