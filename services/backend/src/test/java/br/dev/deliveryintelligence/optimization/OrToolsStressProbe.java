package br.dev.deliveryintelligence.optimization;

import java.lang.management.ManagementFactory;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfSystemProperty;

import br.dev.deliveryintelligence.optimization.OptimizationBenchmark.Run;
import br.dev.deliveryintelligence.optimization.OptimizationBenchmark.Scenario;
import br.dev.deliveryintelligence.optimization.strategy.OrToolsSolver;

/**
 * CTO REVIEW 004, Missão 3: otimizações consecutivas e simultâneas, RSS acumulado, CPU e respeito ao limite de tempo.
 * Sob demanda: {@code ./mvnw test -Dtest=OrToolsStressProbe -Dstress=true [-Dstress.label=...]}; acrescenta seções a
 * target/ortools-stress.md. Sem GC forçado durante a série consecutiva: o objetivo é ver se a memória nativa só é
 * devolvida quando o coletor roda (finalizer), como acontece sem {@code delete()} explícito.
 */
@EnabledIfSystemProperty(named = "stress", matches = "true")
class OrToolsStressProbe {

	static final int CONSECUTIVE = Integer.getInteger("stress.consecutive", 300);

	static final Duration LIMIT = Duration.ofMillis(200);

	@Test
	void run() throws Exception {
		String label = System.getProperty("stress.label", "atual");
		StringBuilder out = new StringBuilder();
		OptimizationProblem p50 = OptimizationBenchmark
			.problem(new Run("sintética", Scenario.DISPERSO, Objective.DURATION, 50), null);
		OrToolsSolver solver = new OrToolsSolver();
		solver.solve(p50, Objective.DURATION, SolverLimits.defaults(), LIMIT); // carrega a lib nativa
		System.gc();

		// 1) Consecutivas: RSS e heap a cada 50 resoluções
		out.append("### ").append(label).append(" — ").append(CONSECUTIVE)
			.append(" resoluções consecutivas (50 paradas, limite 200 ms)\n\n| Resoluções | RSS (MB) | Heap usado (MB) |\n|---|---|---|\n");
		row(out, 0);
		for (int i = 1; i <= CONSECUTIVE; i++) {
			solver.solve(p50, Objective.DURATION, SolverLimits.defaults(), LIMIT);
			if (i % 50 == 0) {
				row(out, i);
			}
		}
		System.gc();
		Thread.sleep(500);
		System.runFinalization();
		System.gc();
		Thread.sleep(500);
		out.append("| depois de GC + finalização | ").append(mb(OptimizationBenchmark.rssBytes())).append(" | ")
			.append(mb(OptimizationBenchmark.usedHeap())).append(" |\n\n");

		// 2) Simultâneas: 1, 2, 4 e 8 em paralelo, cada uma com limite de 2 s (100 paradas)
		OptimizationProblem p100 = OptimizationBenchmark
			.problem(new Run("sintética", Scenario.DISPERSO, Objective.DURATION, 100), null);
		Duration limit = Duration.ofSeconds(2);
		out.append("### ").append(label)
			.append(" — simultâneas (100 paradas, limite 2 s cada)\n\n| Em paralelo | Tempo de parede (ms) | Maior tempo de uma (ms) | CPU do processo (s) | RSS pico (MB) | Todas com solução |\n|---|---|---|---|---|---|\n");
		var os = (com.sun.management.OperatingSystemMXBean) ManagementFactory.getOperatingSystemMXBean();
		for (int threads : new int[] { 1, 2, 4, 8 }) {
			long cpu0 = os.getProcessCpuTime();
			long t0 = System.nanoTime();
			long[] rssPeak = { OptimizationBenchmark.rssBytes() };
			Thread sampler = Thread.ofPlatform().daemon().start(() -> {
				while (!Thread.currentThread().isInterrupted()) {
					rssPeak[0] = Math.max(rssPeak[0], OptimizationBenchmark.rssBytes());
					try {
						Thread.sleep(50);
					}
					catch (InterruptedException e) {
						return;
					}
				}
			});
			List<Future<OrToolsSolver.Outcome>> futures = new ArrayList<>();
			try (ExecutorService pool = Executors.newFixedThreadPool(threads)) {
				for (int k = 0; k < threads; k++) {
					futures.add(pool.submit(() -> solver.solve(p100, Objective.DURATION, SolverLimits.defaults(), limit)));
				}
				long slowest = 0;
				boolean allSolved = true;
				for (var f : futures) {
					var o = f.get();
					slowest = Math.max(slowest, o.solveMillis());
					allSolved &= o.sequence() != null && o.sequence().size() == 100;
				}
				sampler.interrupt();
				long wall = (System.nanoTime() - t0) / 1_000_000;
				out.append(String.format(Locale.ROOT, "| %d | %d | %d | %.1f | %d | %s |%n", threads, wall, slowest,
						(os.getProcessCpuTime() - cpu0) / 1e9, mb(rssPeak[0]), allSolved ? "sim" : "NÃO"));
			}
		}
		out.append('\n');
		Path file = Path.of("target", "ortools-stress.md");
		Files.writeString(file, out.toString(), Files.exists(file) ? java.nio.file.StandardOpenOption.APPEND
				: java.nio.file.StandardOpenOption.CREATE);
		System.out.print(out);
	}

	static void row(StringBuilder out, int i) {
		out.append("| ").append(i).append(" | ").append(mb(OptimizationBenchmark.rssBytes())).append(" | ")
			.append(mb(OptimizationBenchmark.usedHeap())).append(" |\n");
	}

	static long mb(long bytes) {
		return bytes / 1_048_576;
	}

}
