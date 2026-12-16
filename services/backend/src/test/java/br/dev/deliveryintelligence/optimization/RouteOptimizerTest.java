package br.dev.deliveryintelligence.optimization;

import static org.assertj.core.api.Assertions.assertThat;

import java.time.Duration;
import java.util.List;
import java.util.stream.IntStream;

import org.junit.jupiter.api.Test;

import com.google.ortools.constraintsolver.RoutingSearchStatus;

import br.dev.deliveryintelligence.optimization.RouteEvaluation.Violation;
import br.dev.deliveryintelligence.optimization.strategy.OrToolsSolver;

class RouteOptimizerTest {

	static final SolverLimits FAST = new SolverLimits(Duration.ofMillis(400), Duration.ofMillis(400),
			Duration.ofMillis(400), Duration.ofMillis(400), 48 * 3600, 10);

	static OptimizationProblem problem(int n, long seed) {
		List<Visit> vs = IntStream.range(0, n).mapToObj(i -> new Visit("S" + i, 60, null, null, null, false)).toList();
		return new OptimizationProblem(SyntheticMatrix.random(n + 1, seed), vs, EndMode.RETURN_TO_START,
				vs.stream().map(Visit::id).toList());
	}

	/** OR-Tools "falso" que devolve uma sequência fixa com o status pedido. */
	static OrToolsSolver returning(List<String> sequence, RoutingSearchStatus.Value status) {
		return new OrToolsSolver() {
			@Override
			public Outcome solve(OptimizationProblem p, Objective o, SolverLimits l, java.time.Duration t,
					java.util.function.BooleanSupplier stop) {
				return new Outcome(sequence, status, 1);
			}
		};
	}

	@Test
	void comparesAllStrategiesOnTheSameMatrixAndReportsGains() {
		var result = new RouteOptimizer().optimize(problem(30, 3), Objective.DISTANCE, FAST);
		assertThat(result.candidates()).extracting(OptimizationResult.Candidate::strategy)
			.containsExactly("ORIGINAL_ORDER", "NEAREST_NEIGHBOR", "OR_TOOLS");
		assertThat(result.evaluation().feasible()).isTrue();
		assertThat(result.quality()).isNotEqualTo(SolutionQuality.INFEASIBLE);
		assertThat(result.gainOverOriginalPct()).isNotNull().isGreaterThan(0.0);
		assertThat(result.gainOverNearestNeighborPct()).isNotNull().isGreaterThanOrEqualTo(0.0);
		// o escolhido nunca é pior que nenhuma candidata válida
		long chosen = result.candidates().stream().filter(c -> c.strategy().equals(result.chosenStrategy())).findFirst()
			.orElseThrow().score();
		assertThat(result.candidates()).filteredOn(c -> c.evaluation() != null && c.evaluation().feasible())
			.allSatisfy(c -> assertThat(c.score()).isGreaterThanOrEqualTo(chosen));
	}

	@Test
	void keepsTheBestValidBaselineWhenOrToolsIsWorse() {
		var p = problem(12, 5);
		List<String> reversedOriginal = new java.util.ArrayList<>(p.currentSequence());
		java.util.Collections.reverse(reversedOriginal);
		var nnScore = RouteOptimizer.score(RouteValidator.evaluate(p,
				new br.dev.deliveryintelligence.optimization.strategy.NearestNeighborStrategy().sequence(p, Objective.DISTANCE)),
				Objective.DISTANCE, FAST);
		// OR-Tools devolvendo uma sequência pior que o vizinho mais próximo
		var worse = returning(reversedOriginal, RoutingSearchStatus.Value.ROUTING_SUCCESS);
		var result = new RouteOptimizer(worse).optimize(p, Objective.DISTANCE, FAST);
		if (RouteOptimizer.score(RouteValidator.evaluate(p, reversedOriginal), Objective.DISTANCE, FAST) > nnScore) {
			assertThat(result.chosenStrategy()).isNotEqualTo("OR_TOOLS");
		}
		assertThat(result.quality()).isEqualTo(SolutionQuality.FEASIBLE_APPROXIMATE);
	}

	@Test
	void invalidOrToolsSequenceNeverWins() {
		var p = problem(8, 9);
		var broken = returning(List.of("S0", "S0", "S1"), RoutingSearchStatus.Value.ROUTING_OPTIMAL);
		var result = new RouteOptimizer(broken).optimize(p, Objective.DISTANCE, FAST);
		assertThat(result.chosenStrategy()).isNotEqualTo("OR_TOOLS");
		var orTools = result.candidates().get(2);
		assertThat(orTools.evaluation().hardViolations()).extracting(Violation::type)
			.contains(Violation.Type.DUPLICATE_VISIT, Violation.Type.MISSING_VISIT);
	}

	@Test
	void optimalOnlyWithProofFromTheSolver() {
		var p = problem(8, 11);
		List<String> nn = new br.dev.deliveryintelligence.optimization.strategy.NearestNeighborStrategy().sequence(p, Objective.DISTANCE);
		var success = new RouteOptimizer(returning(nn, RoutingSearchStatus.Value.ROUTING_SUCCESS)).optimize(p, Objective.DISTANCE, FAST);
		assertThat(success.quality()).isEqualTo(SolutionQuality.FEASIBLE_APPROXIMATE);
		var proven = new RouteOptimizer(returning(nn, RoutingSearchStatus.Value.ROUTING_OPTIMAL)).optimize(p, Objective.DISTANCE, FAST);
		// mesma sequência das baselines: empate favorece a baseline, então nem aqui vira OPTIMAL sem o OR-Tools ganhar
		assertThat(proven.quality()).isIn(SolutionQuality.OPTIMAL, SolutionQuality.FEASIBLE_APPROXIMATE);
		if (!proven.chosenStrategy().equals("OR_TOOLS")) {
			assertThat(proven.quality()).isEqualTo(SolutionQuality.FEASIBLE_APPROXIMATE);
		}
	}

	@Test
	void noSolutionFromOrToolsAndInfeasibleBaselinesIsInfeasible() {
		long[][] m = { { 0, 1000, 1000 }, { 1000, 0, 1000 }, { 1000, 1000, 0 } };
		List<Visit> vs = List.of(new Visit("A", 0, 0, 1100, null, false, true), new Visit("B", 0, 0, 1100, null, false, true));
		var p = new OptimizationProblem(SyntheticMatrix.of(m), vs, EndMode.OPEN, List.of("A", "B"));
		var result = new RouteOptimizer().optimize(p, Objective.DURATION, FAST);
		assertThat(result.quality()).isEqualTo(SolutionQuality.INFEASIBLE);
		assertThat(result.evaluation().hardViolations()).extracting(Violation::type).contains(Violation.Type.TIME_WINDOW_MISSED);
		assertThat(result.gainOverOriginalPct()).isNull();
	}

	@Test
	void preferenceViolationsDoNotMakeARouteInfeasible() {
		long[][] m = { { 0, 1000, 1000 }, { 1000, 0, 1000 }, { 1000, 1000, 0 } };
		List<Visit> vs = List.of(new Visit("A", 0, 0, 1100, null, false, false), new Visit("B", 0, 0, 1100, null, false, false));
		var p = new OptimizationProblem(SyntheticMatrix.of(m), vs, EndMode.OPEN, List.of("A", "B"));
		var result = new RouteOptimizer().optimize(p, Objective.DURATION, FAST);
		assertThat(result.quality()).isEqualTo(SolutionQuality.FEASIBLE_APPROXIMATE);
		assertThat(result.evaluation().hardViolations()).isEmpty();
		assertThat(result.evaluation().softViolations()).extracting(Violation::type)
			.containsExactly(Violation.Type.PREFERRED_WINDOW_MISSED);
		assertThat(result.evaluation().lateS()).isEqualTo(900);
	}

}
