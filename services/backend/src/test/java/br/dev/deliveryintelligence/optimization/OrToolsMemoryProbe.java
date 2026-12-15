package br.dev.deliveryintelligence.optimization;

import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.util.Locale;
import java.util.concurrent.atomic.AtomicLong;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfSystemProperty;

import br.dev.deliveryintelligence.optimization.OptimizationBenchmark.Run;
import br.dev.deliveryintelligence.optimization.OptimizationBenchmark.Scenario;
import br.dev.deliveryintelligence.optimization.strategy.OrToolsSolver;

/**
 * CTO REVIEW 003, item 13: memória nativa do OR-Tools medida numa JVM nova por tamanho (o benchmark principal
 * reaproveita a mesma JVM e por isso não enxerga o crescimento do RSS). Mede o RSS do processo antes de carregar
 * a biblioteca nativa, logo depois de carregá-la e o pico durante uma resolução, descontando o heap Java.
 * Uso: {@code ./mvnw test -Dtest=OrToolsMemoryProbe -Dprobe.stops=200}; acrescenta uma linha a
 * target/ortools-memory.md.
 */
@EnabledIfSystemProperty(named = "probe.stops", matches = "\\d+")
class OrToolsMemoryProbe {

	@Test
	void measure() throws Exception {
		int stops = Integer.getInteger("probe.stops");
		OptimizationProblem problem = OptimizationBenchmark
			.problem(new Run("sintética", Scenario.DISPERSO, Objective.DURATION, stops), null);
		System.gc();
		long rssBefore = OptimizationBenchmark.rssBytes();
		long heapBefore = OptimizationBenchmark.usedHeap();

		com.google.ortools.Loader.loadNativeLibraries();
		long rssLoaded = OptimizationBenchmark.rssBytes();

		AtomicLong rssPeak = new AtomicLong(rssLoaded);
		AtomicLong heapPeak = new AtomicLong(heapBefore);
		Thread sampler = Thread.ofPlatform().daemon().start(() -> {
			while (!Thread.currentThread().isInterrupted()) {
				rssPeak.accumulateAndGet(OptimizationBenchmark.rssBytes(), Math::max);
				heapPeak.accumulateAndGet(OptimizationBenchmark.usedHeap(), Math::max);
				try {
					Thread.sleep(20);
				}
				catch (InterruptedException e) {
					return;
				}
			}
		});
		OrToolsSolver.Outcome outcome = new OrToolsSolver().solve(problem, Objective.DURATION, SolverLimits.defaults());
		sampler.interrupt();
		sampler.join();
		rssPeak.accumulateAndGet(OptimizationBenchmark.rssBytes(), Math::max);

		long mb = 1_048_576;
		long libMb = (rssLoaded - rssBefore) / mb;
		long solvePeakMb = (rssPeak.get() - rssLoaded) / mb;
		long heapDeltaMb = Math.max(0, heapPeak.get() - heapBefore) / mb;
		long nativeSolveMb = Math.max(0, solvePeakMb - heapDeltaMb);
		String line = String.format(Locale.ROOT, "| %d | %d | %d | %d | %d | %d | %s | %d |%n", stops, rssBefore / mb,
				libMb, solvePeakMb, heapDeltaMb, nativeSolveMb, outcome.status(), outcome.solveMillis());
		Path out = Path.of("target", "ortools-memory.md");
		if (!Files.exists(out)) {
			Files.writeString(out, "| Paradas | RSS base (MB) | Carga da lib nativa Δ (MB) | Pico na resolução Δ (MB) "
					+ "| Heap Δ (MB) | Nativo na resolução ≈ (MB) | Status | Solver (ms) |\n|---|---|---|---|---|---|---|---|\n");
		}
		Files.writeString(out, line, StandardOpenOption.APPEND);
		System.out.print("PROBE " + line);
	}

}
