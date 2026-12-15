package br.dev.deliveryintelligence.optimization;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.util.List;

import org.junit.jupiter.api.Test;

import br.dev.deliveryintelligence.optimization.RouteEvaluation.Violation;
import br.dev.deliveryintelligence.optimization.RouteEvaluation.Violation.Type;
import br.dev.deliveryintelligence.routing.TravelMatrix;

class RouteValidatorTest {

	static final long X = TravelMatrix.UNREACHABLE;

	// 0 = partida; 1 = A; 2 = B; 3 = C. Assimétrica: A→B = 5, B→A = 9.
	static final long[][] M = { { 0, 10, 20, 30 }, { 10, 0, 5, 25 }, { 20, 9, 0, 7 }, { 30, 25, 7, 0 } };

	static OptimizationProblem problem(EndMode end, List<Visit> visits, long[][] m) {
		return new OptimizationProblem(SyntheticMatrix.of(m), visits, end, visits.stream().map(Visit::id).toList());
	}

	static List<Visit> abc() {
		return List.of(Visit.simple("A"), Visit.simple("B"), Visit.simple("C"));
	}

	@Test
	void totalsComeOnlyFromTheMatrixForEachEndMode() {
		var ret = RouteValidator.evaluate(problem(EndMode.RETURN_TO_START, abc(), M), List.of("A", "B", "C"));
		assertThat(ret.feasible()).isTrue();
		assertThat(ret.distanceM()).isEqualTo(10 + 5 + 7 + 30);
		assertThat(ret.legs()).hasSize(4);

		var open = RouteValidator.evaluate(problem(EndMode.OPEN, abc(), M), List.of("A", "B", "C"));
		assertThat(open.distanceM()).isEqualTo(10 + 5 + 7);
		assertThat(open.legs()).hasSize(3);

		long[][] withEnd = { { 0, 10, 20, 30, 50 }, { 10, 0, 5, 25, 40 }, { 20, 9, 0, 7, 30 }, { 30, 25, 7, 0, 3 },
				{ 50, 40, 30, 3, 0 } };
		var fixed = RouteValidator.evaluate(problem(EndMode.FIXED_END, abc(), withEnd), List.of("A", "B", "C"));
		assertThat(fixed.distanceM()).isEqualTo(10 + 5 + 7 + 3);

		// Assimetria: a ordem inversa custa diferente.
		var reverse = RouteValidator.evaluate(problem(EndMode.OPEN, abc(), M), List.of("C", "B", "A"));
		assertThat(reverse.distanceM()).isEqualTo(30 + 7 + 9);
	}

	@Test
	void coverageAndDuplicatesAreDetected() {
		var p = problem(EndMode.OPEN, abc(), M);
		assertThat(RouteValidator.evaluate(p, List.of("A", "B")).violations())
			.containsExactly(new Violation(Type.MISSING_VISIT, "C"));
		assertThat(RouteValidator.evaluate(p, List.of("A", "B", "B", "C")).violations())
			.containsExactly(new Violation(Type.DUPLICATE_VISIT, "B"));
		assertThat(RouteValidator.evaluate(p, List.of("A", "B", "C", "Z")).violations())
			.containsExactly(new Violation(Type.UNKNOWN_VISIT, "Z"));
	}

	@Test
	void unreachableLegsMakeTheRouteInfeasibleNeverOptimal() {
		long[][] m = { { 0, 10, 20, 30 }, { 10, 0, X, 25 }, { 20, 9, 0, 7 }, { 30, 25, 7, 0 } };
		var e = RouteValidator.evaluate(problem(EndMode.OPEN, abc(), m), List.of("A", "B", "C"));
		assertThat(e.feasible()).isFalse();
		assertThat(e.violations()).containsExactly(new Violation(Type.UNREACHABLE_LEG, "B"));
		assertThat(e.distanceM()).isEqualTo(10 + 7); // o trecho impossível não é somado nem estimado
	}

	@Test
	void locksAndSettledStopsMustKeepTheirPositions() {
		List<Visit> visits = List.of(new Visit("A", 0, null, null, null, true), new Visit("B", 0, null, null, 3, false),
				Visit.simple("C"));
		var p = problem(EndMode.OPEN, visits, M);
		assertThat(RouteValidator.evaluate(p, List.of("A", "C", "B")).feasible()).isTrue();
		assertThat(RouteValidator.evaluate(p, List.of("C", "A", "B")).violations())
			.containsExactly(new Violation(Type.SETTLED_MOVED, "A"));
		assertThat(RouteValidator.evaluate(p, List.of("A", "B", "C")).violations())
			.containsExactly(new Violation(Type.LOCK_VIOLATED, "B"));
	}

	@Test
	void timeWindowsWaitWhenEarlyAndFailWhenLate() {
		List<Visit> visits = List.of(new Visit("A", 60, 100, 200, null, false), new Visit("B", 30, 0, 120, null, false),
				Visit.simple("C"));
		var e = RouteValidator.evaluate(problem(EndMode.OPEN, visits, M), List.of("A", "B", "C"));
		// chega em A aos 10 s, espera até 100, atende 60 → sai 160; chega em B aos 165 > 120: perdeu a janela.
		assertThat(e.waitS()).isEqualTo(90);
		assertThat(e.violations()).containsExactly(new Violation(Type.TIME_WINDOW_MISSED, "B"));
		assertThat(e.serviceS()).isEqualTo(90);
		assertThat(e.totalDurationS()).isEqualTo(e.travelS() + 90 + 90);
	}

	@Test
	void preferredWindowsAreSoftViolationsWithLatenessNotHardOnes() {
		List<Visit> visits = List.of(new Visit("A", 0, 0, 5, null, false, false), Visit.simple("B"), Visit.simple("C"));
		var e = RouteValidator.evaluate(problem(EndMode.OPEN, visits, M), List.of("A", "B", "C"));
		assertThat(e.feasible()).isTrue();
		assertThat(e.hardViolations()).isEmpty();
		assertThat(e.softViolations()).containsExactly(new Violation(Type.PREFERRED_WINDOW_MISSED, "A"));
		assertThat(e.lateS()).isEqualTo(5); // chegou aos 10 s numa janela até 5 s
	}

	@Test
	void problemRejectsInconsistentInput() {
		assertThatThrownBy(() -> problem(EndMode.FIXED_END, abc(), M)).isInstanceOf(IllegalArgumentException.class);
		assertThatThrownBy(() -> problem(EndMode.OPEN, List.of(Visit.simple("A"), Visit.simple("A"), Visit.simple("C")), M))
			.isInstanceOf(IllegalArgumentException.class);
		assertThatThrownBy(() -> problem(EndMode.OPEN,
				List.of(new Visit("A", 0, null, null, 2, false), new Visit("B", 0, null, null, 2, false), Visit.simple("C")), M))
			.isInstanceOf(IllegalArgumentException.class);
		assertThatThrownBy(() -> new Visit("A", 0, 100, 50, null, false)).isInstanceOf(IllegalArgumentException.class);
	}

}
