package br.dev.deliveryintelligence.optimization.strategy;

import static org.assertj.core.api.Assertions.assertThat;

import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.Random;
import java.util.stream.IntStream;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.EnumSource;

import br.dev.deliveryintelligence.optimization.EndMode;
import br.dev.deliveryintelligence.optimization.Objective;
import br.dev.deliveryintelligence.optimization.OptimizationProblem;
import br.dev.deliveryintelligence.optimization.RouteEvaluation;
import br.dev.deliveryintelligence.optimization.RouteValidator;
import br.dev.deliveryintelligence.optimization.SolverLimits;
import br.dev.deliveryintelligence.optimization.SyntheticMatrix;
import br.dev.deliveryintelligence.optimization.Visit;
import br.dev.deliveryintelligence.routing.TravelMatrix;

/** OR-Tools conferido contra o ótimo exato (força bruta) em instâncias pequenas e contra as restrições. */
class OrToolsSolverTest {

	static final SolverLimits LIMITS = SolverLimits.defaults();

	static final Duration FAST = Duration.ofMillis(400);

	final OrToolsSolver solver = new OrToolsSolver();

	static List<Visit> visits(int n) {
		return IntStream.range(0, n).mapToObj(i -> new Visit("S" + i, 60, null, null, null, false)).toList();
	}

	static List<String> ids(List<Visit> visits) {
		return visits.stream().map(Visit::id).toList();
	}

	@ParameterizedTest
	@EnumSource(EndMode.class)
	void findsTheExactOptimumOnSmallInstancesForEveryEndMode(EndMode end) {
		for (long seed = 1; seed <= 4; seed++) {
			int n = 6;
			int matrixSize = n + 1 + (end == EndMode.FIXED_END ? 1 : 0);
			var p = new OptimizationProblem(SyntheticMatrix.random(matrixSize, seed), visits(n), end, ids(visits(n)));
			for (Objective objective : Objective.values()) {
				var outcome = solver.solve(p, objective, LIMITS, FAST);
				RouteEvaluation got = RouteValidator.evaluate(p, outcome.sequence());
				assertThat(got.violations()).isEmpty();
				assertThat(got.objectiveValue(objective)).as("seed %d %s %s", seed, end, objective)
					.isEqualTo(bruteForceOptimum(p, objective));
			}
		}
	}

	@Test
	void respectsLockedAndVisitedPositions() {
		int n = 8;
		List<Visit> vs = new ArrayList<>();
		for (int i = 0; i < n; i++) {
			vs.add(new Visit("S" + i, 60, null, null, i == 5 ? 2 : null, i == 0));
		}
		var p = new OptimizationProblem(SyntheticMatrix.random(n + 1, 7), vs, EndMode.RETURN_TO_START, ids(vs));
		var seq = solver.solve(p, Objective.DISTANCE, LIMITS, FAST).sequence();
		assertThat(seq.get(0)).isEqualTo("S0"); // visitada fica na posição 1
		assertThat(seq.get(1)).isEqualTo("S5"); // travada na posição 2
		assertThat(RouteValidator.evaluate(p, seq).violations()).isEmpty();
	}

	@Test
	void neverUsesAnUnreachableArcEvenIfItWouldBeCheapest() {
		long x = TravelMatrix.UNREACHABLE;
		// 0→A e A→B baratíssimos, mas A→B não existe: o solver precisa dar a volta.
		long[][] m = { { 0, 1, 50, 50 }, { 1, 0, x, 40 }, { 50, 30, 0, 30 }, { 50, 40, 30, 0 } };
		var p = new OptimizationProblem(SyntheticMatrix.of(m), visits(3), EndMode.OPEN, ids(visits(3)));
		var seq = solver.solve(p, Objective.DISTANCE, LIMITS, FAST).sequence();
		RouteEvaluation e = RouteValidator.evaluate(p, seq);
		assertThat(e.violations()).isEmpty();
		assertThat(e.distanceM()).isEqualTo(bruteForceOptimum(p, Objective.DISTANCE));
	}

	@Test
	void hardWindowsAreRespectedAndSoftWindowsOnlyCostLateness() {
		long[][] m = { { 0, 600, 600, 600 }, { 600, 0, 600, 600 }, { 600, 600, 0, 600 }, { 600, 600, 600, 0 } };
		// B só pode ser atendida entre 3000 s e 3600 s (obrigatória); C prefere até 700 s.
		List<Visit> vs = List.of(new Visit("A", 120, null, null, null, false),
				new Visit("B", 120, 3000, 3600, null, false, true), new Visit("C", 120, 0, 700, null, false, false));
		var p = new OptimizationProblem(SyntheticMatrix.of(m), vs, EndMode.OPEN, ids(vs));
		var seq = solver.solve(p, Objective.DURATION, LIMITS, FAST).sequence();
		RouteEvaluation e = RouteValidator.evaluate(p, seq);
		assertThat(e.hardViolations()).isEmpty();
		assertThat(seq.get(0)).isEqualTo("C"); // a preferência apertada vai primeiro porque atrasar custa
		assertThat(seq.get(2)).isEqualTo("B");
	}

	@Test
	void impossibleHardWindowsAreNeverReportedAsFeasible() {
		long[][] m = { { 0, 1000, 1000 }, { 1000, 0, 1000 }, { 1000, 1000, 0 } };
		// as duas exigem atendimento antes de 1100 s, mas estão a 1000 s uma da outra
		List<Visit> vs = List.of(new Visit("A", 0, 0, 1100, null, false, true), new Visit("B", 0, 0, 1100, null, false, true));
		var p = new OptimizationProblem(SyntheticMatrix.of(m), vs, EndMode.OPEN, ids(vs));
		// Com penalidade na busca o solver devolve a "menos pior"; o validador a reprova (violação obrigatória).
		var searched = solver.solve(p, Objective.DURATION, LIMITS, FAST);
		assertThat(searched.provenOptimal()).isFalse();
		assertThat(RouteValidator.evaluate(p, searched.sequence()).hardViolations()).isNotEmpty();
		assertThat(RouteValidator.evaluate(p, searched.sequence()).feasible()).isFalse();
		// Com limite rígido no modelo, não há solução.
		var rigid = new OrToolsSolver(com.google.ortools.constraintsolver.FirstSolutionStrategy.Value.PATH_CHEAPEST_ARC,
				com.google.ortools.constraintsolver.FirstSolutionStrategy.Value.PATH_CHEAPEST_ARC, 0);
		assertThat(rigid.solve(p, Objective.DURATION, LIMITS, FAST).sequence()).isNull();
	}

	@Test
	void windowBeyondTheHorizonIsReportedAsNoSolutionNotAsAnError() {
		long[][] m = { { 0, 100 }, { 100, 0 } };
		int beyond = (int) LIMITS.horizonS() + 3600;
		List<Visit> vs = List.of(new Visit("A", 0, beyond, beyond + 600, null, false, true));
		var p = new OptimizationProblem(SyntheticMatrix.of(m), vs, EndMode.OPEN, ids(vs));
		var outcome = solver.solve(p, Objective.DURATION, LIMITS, FAST); // antes: Solver.FailException
		assertThat(outcome.sequence()).isNull();
		assertThat(outcome.status()).isEqualTo(com.google.ortools.constraintsolver.RoutingSearchStatus.Value.ROUTING_INFEASIBLE);
		// e o solver segue utilizável logo depois
		var ok = new OptimizationProblem(SyntheticMatrix.of(m), visits(1), EndMode.OPEN, ids(visits(1)));
		assertThat(solver.solve(ok, Objective.DURATION, LIMITS, FAST).sequence()).containsExactly("S0");
	}

	@Test
	void recoversAfterRepeatedFailuresAndInfeasibleInstances() {
		long[][] m = { { 0, 1000, 1000 }, { 1000, 0, 1000 }, { 1000, 1000, 0 } };
		List<Visit> impossible = List.of(new Visit("A", 0, 0, 1100, null, false, true),
				new Visit("B", 0, 0, 1100, null, false, true));
		var bad = new OptimizationProblem(SyntheticMatrix.of(m), impossible, EndMode.OPEN, ids(impossible));
		var good = new OptimizationProblem(SyntheticMatrix.random(6, 3), visits(5), EndMode.RETURN_TO_START, ids(visits(5)));
		var rigid = new OrToolsSolver(com.google.ortools.constraintsolver.FirstSolutionStrategy.Value.PATH_CHEAPEST_ARC,
				com.google.ortools.constraintsolver.FirstSolutionStrategy.Value.PATH_CHEAPEST_ARC, 0);
		for (int i = 0; i < 20; i++) {
			assertThat(rigid.solve(bad, Objective.DURATION, LIMITS, Duration.ofMillis(50)).sequence()).isNull();
			var ok = rigid.solve(good, Objective.DURATION, LIMITS, Duration.ofMillis(50));
			assertThat(RouteValidator.evaluate(good, ok.sequence()).violations()).isEmpty();
			assertThat(RouteValidator.evaluate(bad, solver.solve(bad, Objective.DURATION, LIMITS, Duration.ofMillis(50))
				.sequence()).feasible()).isFalse();
		}
	}

	@Test
	void respectsTheTimeLimit() {
		var p = new OptimizationProblem(SyntheticMatrix.random(81, 5), visits(80), EndMode.RETURN_TO_START, ids(visits(80)));
		long t0 = System.nanoTime();
		var outcome = solver.solve(p, Objective.DURATION, LIMITS, Duration.ofMillis(500));
		long wallMs = (System.nanoTime() - t0) / 1_000_000;
		assertThat(outcome.sequence()).hasSize(80);
		assertThat(wallMs).isLessThan(500 + 1500); // limite + montagem do modelo + folga de CI
	}

	/** Melhor valor do objetivo entre todas as permutações viáveis (validador decide a viabilidade). */
	static long bruteForceOptimum(OptimizationProblem p, Objective objective) {
		List<String> ids = new ArrayList<>(p.currentSequence());
		long[] best = { Long.MAX_VALUE };
		permute(ids, 0, seq -> {
			RouteEvaluation e = RouteValidator.evaluate(p, seq);
			if (e.violations().isEmpty()) {
				best[0] = Math.min(best[0], e.objectiveValue(objective));
			}
		});
		return best[0];
	}

	static void permute(List<String> a, int k, java.util.function.Consumer<List<String>> visit) {
		if (k == a.size()) {
			visit.accept(List.copyOf(a));
			return;
		}
		for (int i = k; i < a.size(); i++) {
			java.util.Collections.swap(a, k, i);
			permute(a, k + 1, visit);
			java.util.Collections.swap(a, k, i);
		}
	}

	@Test
	void randomInstancesAlwaysValidateWithLocksAndUnreachableArcs() {
		Random random = new Random(42);
		for (int round = 0; round < 6; round++) {
			int n = 10 + random.nextInt(20);
			TravelMatrix base = SyntheticMatrix.random(n + 1, round);
			long[][] d = base.distanceMeters();
			long[][] t = base.durationSeconds();
			for (int k = 0; k < n; k++) { // ~1 arco proibido por parada
				int i = 1 + random.nextInt(n);
				int j = 1 + random.nextInt(n);
				if (i != j) {
					d[i][j] = TravelMatrix.UNREACHABLE;
					t[i][j] = TravelMatrix.UNREACHABLE;
				}
			}
			List<Visit> vs = new ArrayList<>();
			for (int i = 0; i < n; i++) {
				vs.add(new Visit("S" + i, 90, null, null, i == n - 1 ? n : null, false));
			}
			var p = new OptimizationProblem(new TravelMatrix(d, t, "synthetic", true), vs, EndMode.RETURN_TO_START, ids(vs));
			var outcome = solver.solve(p, Objective.DURATION, LIMITS, FAST);
			assertThat(outcome.sequence()).as("rodada %d", round).isNotNull();
			assertThat(RouteValidator.evaluate(p, outcome.sequence()).violations()).as("rodada %d", round).isEmpty();
		}
	}

}
