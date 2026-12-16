package br.dev.deliveryintelligence.optimization;

import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.Optional;

import br.dev.deliveryintelligence.optimization.OptimizationResult.Candidate;
import br.dev.deliveryintelligence.optimization.strategy.NearestNeighborStrategy;
import br.dev.deliveryintelligence.optimization.strategy.OrToolsSolver;
import br.dev.deliveryintelligence.optimization.strategy.OriginalOrderStrategy;

/**
 * Roda ORIGINAL_ORDER, NEAREST_NEIGHBOR e OR-Tools sobre a mesma matriz e o mesmo objetivo, valida TODAS pelo
 * {@link RouteValidator} e escolhe a melhor válida (CTO REVIEW 003). Se o OR-Tools não vencer uma baseline válida, fica
 * a baseline. Só declara {@link SolutionQuality#OPTIMAL} com prova do solver e zero violações.
 */
public final class RouteOptimizer {

	private final OrToolsSolver orTools;

	public RouteOptimizer(OrToolsSolver orTools) {
		this.orTools = orTools;
	}

	public RouteOptimizer() {
		this(new OrToolsSolver());
	}

	public OptimizationResult optimize(OptimizationProblem problem, Objective objective, SolverLimits limits) {
		return optimize(problem, objective, limits, null);
	}

	/** {@code stop}: quando verdadeiro, o OR-Tools encerra a busca e devolve o melhor que tiver (pode ser nada). */
	public OptimizationResult optimize(OptimizationProblem problem, Objective objective, SolverLimits limits,
			java.util.function.BooleanSupplier stop) {
		List<Candidate> candidates = new ArrayList<>();
		candidates.add(baseline(new OriginalOrderStrategy(), problem, objective, limits));
		candidates.add(baseline(new NearestNeighborStrategy(), problem, objective, limits));

		OrToolsSolver.Outcome outcome = orTools.solve(problem, objective, limits, limits.timeFor(problem.size()), stop);
		if (outcome.sequence() != null) {
			RouteEvaluation evaluation = RouteValidator.evaluate(problem, outcome.sequence());
			candidates.add(new Candidate(OrToolsSolver.NAME, outcome.sequence(), evaluation,
					score(evaluation, objective, limits), outcome.solveMillis(), outcome.status().name()));
		}
		else {
			candidates.add(new Candidate(OrToolsSolver.NAME, null, null, Long.MAX_VALUE, outcome.solveMillis(),
					outcome.status().name()));
		}

		// Primeiro quem não viola restrição obrigatória; depois o menor custo (objetivo + penalidade de preferências).
		// Empate favorece a ordem da lista (baselines antes): o OR-Tools só substitui se for estritamente melhor.
		Comparator<Candidate> best = Comparator
			.comparingInt((Candidate c) -> c.evaluation() == null ? Integer.MAX_VALUE : c.evaluation().hardViolations().size())
			.thenComparingLong(Candidate::score);
		Candidate chosen = candidates.stream().filter(c -> c.evaluation() != null).min(best).orElseThrow();

		SolutionQuality quality;
		if (!chosen.evaluation().feasible()) {
			quality = SolutionQuality.INFEASIBLE;
		}
		else if (OrToolsSolver.NAME.equals(chosen.strategy()) && outcome.provenOptimal()
				&& chosen.evaluation().violations().isEmpty()) {
			quality = SolutionQuality.OPTIMAL;
		}
		else {
			quality = SolutionQuality.FEASIBLE_APPROXIMATE;
		}
		return new OptimizationResult(objective, chosen.strategy(), chosen.sequence(), quality, chosen.evaluation(),
				List.copyOf(candidates), gain(chosen, find(candidates, "ORIGINAL_ORDER")),
				gain(chosen, find(candidates, "NEAREST_NEIGHBOR")));
	}

	private static Candidate baseline(SequenceStrategy strategy, OptimizationProblem problem, Objective objective,
			SolverLimits limits) {
		long started = System.nanoTime();
		List<String> sequence = strategy.sequence(problem, objective);
		long millis = (System.nanoTime() - started) / 1_000_000;
		RouteEvaluation evaluation = RouteValidator.evaluate(problem, sequence);
		return new Candidate(strategy.name(), sequence, evaluation, score(evaluation, objective, limits), millis, null);
	}

	/** Mesmo peso de atraso usado no modelo do OR-Tools, para a comparação ser justa. */
	static long score(RouteEvaluation evaluation, Objective objective, SolverLimits limits) {
		return evaluation.objectiveValue(objective) + evaluation.lateS() * limits.softWindowPenaltyPerSecond();
	}

	private static Optional<Candidate> find(List<Candidate> candidates, String name) {
		return candidates.stream().filter(c -> c.strategy().equals(name)).findFirst();
	}

	private static Double gain(Candidate chosen, Optional<Candidate> reference) {
		if (reference.isEmpty() || reference.get().evaluation() == null || !reference.get().evaluation().feasible()
				|| !chosen.evaluation().feasible() || reference.get().score() == 0) {
			return null;
		}
		return 100.0 * (reference.get().score() - chosen.score()) / reference.get().score();
	}

}
