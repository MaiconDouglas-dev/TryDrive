package br.dev.deliveryintelligence.optimization;

import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Locale;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfSystemProperty;

import com.google.ortools.constraintsolver.FirstSolutionStrategy;

import br.dev.deliveryintelligence.optimization.OptimizationBenchmark.Run;
import br.dev.deliveryintelligence.optimization.OptimizationBenchmark.Scenario;
import br.dev.deliveryintelligence.optimization.strategy.OrToolsSolver;

/**
 * CTO REVIEW 004: qual solução inicial acha rota viável quando há janelas obrigatórias? Instâncias JANELAS_VIAVEIS
 * (viabilidade garantida por certificado). Sob demanda: {@code -Dexperiment=true}; grava target/first-solution.md.
 */
@EnabledIfSystemProperty(named = "experiment", matches = "true")
class FirstSolutionExperiment {

	@Test
	void run() throws Exception {
		record Variant(String name, FirstSolutionStrategy.Value first, long penalty) {
		}
		var pca = FirstSolutionStrategy.Value.PATH_CHEAPEST_ARC;
		var lci = FirstSolutionStrategy.Value.LOCAL_CHEAPEST_INSERTION;
		var pci = FirstSolutionStrategy.Value.PARALLEL_CHEAPEST_INSERTION;
		Variant[] variants = { new Variant("PATH_CHEAPEST_ARC, rígida", pca, 0),
				new Variant("LOCAL_CHEAPEST_INSERTION, rígida", lci, 0),
				new Variant("PARALLEL_CHEAPEST_INSERTION, rígida", pci, 0),
				new Variant("PATH_CHEAPEST_ARC, penalidade na busca", pca, 100_000),
				new Variant("LOCAL_CHEAPEST_INSERTION, penalidade na busca", lci, 100_000) };
		StringBuilder out = new StringBuilder(
				"| Paradas | Estratégia inicial | Viável | Duração (min) | Certificado (min) | Solver (ms) |\n|---|---|---|---|---|---|\n");
		for (int n : new int[] { 20, 50, 100, 200 }) {
			OptimizationProblem p = OptimizationBenchmark
				.problem(new Run("sintética", Scenario.JANELAS_VIAVEIS, Objective.DURATION, n), null);
			long certificate = OptimizationBenchmark.certificateDuration(p);
			for (var variant : variants) {
				var outcome = new OrToolsSolver(variant.first(), variant.first(), variant.penalty()).solve(p, Objective.DURATION, SolverLimits.defaults());
				String feasible = "não achou";
				String duration = "—";
				if (outcome.sequence() != null) {
					RouteEvaluation e = RouteValidator.evaluate(p, outcome.sequence());
					feasible = e.feasible() ? "sim" : "NÃO (" + e.hardViolations().size() + ")";
					duration = String.format(Locale.ROOT, "%.1f", e.totalDurationS() / 60.0);
				}
				out.append(String.format(Locale.ROOT, "| %d | %s | %s | %s | %.1f | %d |%n", n, variant.name(), feasible, duration,
						certificate / 60.0, outcome.solveMillis()));
				System.out.print(out.substring(out.lastIndexOf("\n|", out.length() - 2) + 1));
			}
		}
		Files.writeString(Path.of("target", "first-solution.md"), out.toString());
	}

}
