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

		CONCENTRADO, DISPERSO, JANELAS_CONFLITANTES, INALCANCAVEIS,
		/** Janelas obrigatórias construídas em volta de uma rota que existe: viabilidade garantida por certificado. */
		JANELAS_VIAVEIS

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
			runs.add(new Run("sintética", Scenario.JANELAS_VIAVEIS, Objective.DURATION, n));
			runs.add(new Run("sintética", Scenario.INALCANCAVEIS, Objective.DISTANCE, n));
			if (osrmUrl != null) {
				runs.add(new Run("OSRM", Scenario.CONCENTRADO, Objective.DURATION, n));
				runs.add(new Run("OSRM", Scenario.DISPERSO, Objective.DURATION, n));
				runs.add(new Run("OSRM", Scenario.DISPERSO, Objective.DISTANCE, n));
				runs.add(new Run("OSRM", Scenario.JANELAS_CONFLITANTES, Objective.DURATION, n));
				runs.add(new Run("OSRM", Scenario.JANELAS_VIAVEIS, Objective.DURATION, n));
			}
		}
		// Filtros opcionais para repetir só o que mudou: -Dbenchmark.objectives=DURATION -Dbenchmark.scenarios=A,B
		String objectives = System.getProperty("benchmark.objectives");
		String scenarios = System.getProperty("benchmark.scenarios");
		runs.removeIf(r -> objectives != null && !List.of(objectives.split(",")).contains(r.objective().name()));
		runs.removeIf(r -> scenarios != null && !List.of(scenarios.split(",")).contains(r.scenario().name()));
		String sizes = System.getProperty("benchmark.sizes");
		runs.removeIf(r -> sizes != null && !List.of(sizes.split(",")).contains(Integer.toString(r.stops())));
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
		report.append("Ganhos separados (CTO REVIEW 004): **Δ distância** e **Δ duração** são reduções físicas estimadas pela matriz; "
				+ "**Δ pontuação** inclui a penalidade de atraso em preferências e não é economia de km ou tempo. "
				+ "\"—\" = comparação inválida (uma das rotas viola restrição obrigatória). Certificado = duração da rota viável "
				+ "usada para construir as janelas (só JANELAS_VIAVEIS).\n\n");
		report.append("| Fonte | Cenário | Objetivo | Paradas | Escolhida | Qualidade | Distância (km) | Duração total (min) | Desloc. (min) | Atend. (min) | Espera (min) | Atraso pref. (min) | Viol. obrig./pref. | × original: Δ dist / Δ dur / Δ pont. | × vizinho: Δ dist / Δ dur / Δ pont. | Certificado (min) | Solver mediana (ms) | Solver p95 (ms) | Heap pico Δ (MB) |\n");
		report.append("|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|\n");
		RouteOptimizer optimizer = new RouteOptimizer();
		for (Run run : runs) {
			OptimizationProblem problem = problem(run, osrm);
			long[] solveMs = new long[REPETITIONS];
			long[] heapPeak = new long[REPETITIONS];
			OptimizationResult last = null;
			for (int rep = 0; rep < REPETITIONS; rep++) {
				System.gc();
				long heapBase = usedHeap();
				AtomicLong heapMax = new AtomicLong(heapBase);
				Thread sampler = Thread.ofPlatform().daemon().start(() -> {
					while (!Thread.currentThread().isInterrupted()) {
						heapMax.accumulateAndGet(usedHeap(), Math::max);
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
			}
			RouteEvaluation e = last.evaluation();
			long heapMb = median(heapPeak) / 1_048_576;
			OptimizationResult.Candidate original = last.candidates().get(0);
			OptimizationResult.Candidate nearest = last.candidates().get(1);
			Long certificate = run.scenario() == Scenario.JANELAS_VIAVEIS ? certificateDuration(problem) : null;
			report.append(String.format(Locale.ROOT,
					"| %s | %s | %s | %d | %s | %s | %.1f | %.1f | %.1f | %.1f | %.1f | %.1f | %d / %d | %s | %s | %s | %d | %d | %d |%n",
					run.source(), run.scenario(), run.objective(), run.stops(), last.chosenStrategy(), last.quality(),
					e.distanceM() / 1000.0, e.totalDurationS() / 60.0, e.travelS() / 60.0, e.serviceS() / 60.0,
					e.waitS() / 60.0, e.lateS() / 60.0, e.hardViolations().size(), e.softViolations().size(),
					gains(original, last), gains(nearest, last),
					certificate == null ? "—" : String.format(Locale.ROOT, "%.1f", certificate / 60.0), median(solveMs),
					percentile95(solveMs), heapMb));
			System.out.println(report.substring(report.lastIndexOf("\n|", report.length() - 2) + 1));
			assertThat(last.evaluation()).isNotNull();
		}
		Path out = Path.of("target", System.getProperty("benchmark.out", "optimization-benchmark.md"));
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
		if (run.scenario() == Scenario.JANELAS_VIAVEIS) {
			visits = feasibleWindows(visits, matrix, random);
		}
		List<String> current = visits.stream().map(Visit::id).toList(); // ordem "como veio da lista"
		OptimizationProblem built = new OptimizationProblem(matrix, visits, EndMode.RETURN_TO_START, current);
		if (run.scenario() == Scenario.JANELAS_VIAVEIS) {
			CERTIFICATES.put(built, LAST_CERTIFICATE.get());
		}
		return built;
	}

	/** Ordem embaralhada que serve de certificado: as janelas obrigatórias são construídas em volta dela. */
	static final java.util.Map<OptimizationProblem, List<String>> CERTIFICATES = new java.util.IdentityHashMap<>();

	private static final ThreadLocal<List<String>> LAST_CERTIFICATE = new ThreadLocal<>();

	/**
	 * Monta uma ordem, calcula os horários de chegada nela e dá a 30% das paradas uma janela OBRIGATÓRIA de 20 a
	 * 60 min em volta da chegada (começa até 30 min antes, termina 10 a 60 min depois) e a 10% uma preferência de 15 min.
	 * A ordem sorteada cumpre todas as janelas: a instância tem solução viável conhecida.
	 */
	static List<Visit> feasibleWindows(List<Visit> visits, TravelMatrix matrix, Random random) {
		// Rota realista (vizinho mais próximo) perturbada por n/5 inversões de trechos: viável e plausível para um
		// dia de trabalho, mas diferente das baselines.
		List<Integer> order = new ArrayList<>();
		boolean[] used = new boolean[visits.size()];
		int at = 0;
		for (int k = 0; k < visits.size(); k++) {
			int best = -1;
			for (int i = 0; i < visits.size(); i++) {
				if (!used[i] && matrix.reachable(at, i + 1)
						&& (best < 0 || matrix.duration(at, i + 1) < matrix.duration(at, best + 1))) {
					best = i;
				}
			}
			used[best] = true;
			order.add(best);
			at = best + 1;
		}
		for (int k = 0; k < Math.max(1, visits.size() / 5); k++) {
			int a = random.nextInt(visits.size());
			int b = random.nextInt(visits.size());
			java.util.Collections.reverse(order.subList(Math.min(a, b), Math.max(a, b) + 1));
		}
		long[] arrival = new long[visits.size()];
		long clock = 0;
		int previous = 0;
		for (int i : order) {
			int node = i + 1;
			if (!matrix.reachable(previous, node)) {
				throw new IllegalStateException("Certificado com trecho inalcançável; trocar semente");
			}
			clock += matrix.duration(previous, node);
			arrival[i] = clock;
			clock += visits.get(i).serviceTimeS();
			previous = node;
		}
		List<Visit> out = new ArrayList<>();
		for (int i = 0; i < visits.size(); i++) {
			Visit v = visits.get(i);
			int kind = random.nextInt(10);
			if (kind < 3) {
				int start = (int) Math.max(0, arrival[i] - random.nextInt(1801));
				int end = (int) arrival[i] + 600 + random.nextInt(3001);
				out.add(new Visit(v.id(), v.serviceTimeS(), start, end, null, false, true));
			}
			else if (kind < 4) {
				int start = (int) Math.max(0, arrival[i] - 450);
				out.add(new Visit(v.id(), v.serviceTimeS(), start, start + 900, null, false, false));
			}
			else {
				out.add(new Visit(v.id(), v.serviceTimeS(), null, null, null, false));
			}
		}
		LAST_CERTIFICATE.set(order.stream().map(i -> visits.get(i).id()).toList());
		return out;
	}

	/** Duração da rota-certificado, conferida pelo validador (tem de ser viável, ou o gerador está errado). */
	static long certificateDuration(OptimizationProblem problem) {
		List<String> certificate = CERTIFICATES.get(problem);
		RouteEvaluation e = RouteValidator.evaluate(problem, certificate);
		assertThat(e.hardViolations()).as("certificado tem de ser viável").isEmpty();
		return e.totalDurationS();
	}

	static String gains(OptimizationResult.Candidate reference, OptimizationResult chosen) {
		RouteEvaluation r = reference.evaluation();
		RouteEvaluation c = chosen.evaluation();
		if (r == null || !r.feasible() || !c.feasible()) {
			return "— / — / —";
		}
		long chosenScore = chosen.candidates().stream().filter(k -> k.strategy().equals(chosen.chosenStrategy()))
			.findFirst().orElseThrow().score();
		return pctOf(r.distanceM(), c.distanceM()) + " / " + pctOf(r.totalDurationS(), c.totalDurationS()) + " / "
				+ pctOf(reference.score(), chosenScore);
	}

	static String pctOf(long reference, long value) {
		return reference == 0 ? "—" : String.format(Locale.ROOT, "%.1f%%", 100.0 * (reference - value) / reference);
	}

	static TravelMatrix syntheticMatrix(Scenario scenario, int n, Random random) {
		// JANELAS_VIAVEIS: 5 km x 5 km, para a rota-certificado caber num dia de trabalho mesmo com 200 paradas
		int extent = scenario == Scenario.CONCENTRADO ? 2_000 : scenario == Scenario.JANELAS_VIAVEIS ? 5_000 : 20_000;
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
		if (scenario == Scenario.CONCENTRADO || scenario == Scenario.JANELAS_VIAVEIS) { // ~3 km x 3 km em Pinheiros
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
