package br.dev.deliveryintelligence.optimization;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.List;

import org.junit.jupiter.api.Test;

import br.dev.deliveryintelligence.optimization.ConstraintConflict.Type;
import br.dev.deliveryintelligence.routing.TravelMatrix;

class FutureRouteTest {

	@Test
	void completedStopsLeaveTheProblemAndTheirTotals() {
		List<Visit> visits = List.of(new Visit("A", 60, null, null, null, true), new Visit("B", 60, null, null, null, true),
				Visit.simple("C"), Visit.simple("D"));
		FutureRoute future = FutureRoute.plan(visits, List.of("A", "B", "C", "D"), EndMode.OPEN, 1800);
		assertThat(future.completed()).containsExactly("A", "B");
		assertThat(future.remainingOrder()).containsExactly("C", "D");

		// Matriz pedida a partir da posição ATUAL (nó 0), sem os trechos já percorridos.
		long[][] m = { { 0, 100, 300 }, { 100, 0, 150 }, { 300, 150, 0 } };
		var prepared = future.problem(SyntheticMatrix.of(m));
		var evaluation = RouteValidator.evaluate(prepared.problem(), List.of("C", "D"));
		assertThat(evaluation.distanceM()).isEqualTo(100 + 150);
		assertThat(prepared.conflicts()).isEmpty();
	}

	@Test
	void windowsShiftByElapsedTimeAndClosedOnesBecomeLateness() {
		List<Visit> visits = List.of(new Visit("A", 0, null, null, null, true),
				new Visit("B", 0, 3600, 7200, null, false, true), new Visit("C", 0, 0, 1000, null, false, true));
		FutureRoute future = FutureRoute.plan(visits, List.of("A", "B", "C"), EndMode.OPEN, 1800);
		Visit b = future.remaining().get(0);
		assertThat(b.windowStartS()).isEqualTo(1800);
		assertThat(b.windowEndS()).isEqualTo(5400);
		assertThat(b.windowHard()).isTrue();
		Visit c = future.remaining().get(1);
		assertThat(c.windowHard()).isFalse(); // continua na rota, como preferência já atrasada
		assertThat(future.conflicts()).containsExactly(new ConstraintConflict(Type.WINDOW_ALREADY_CLOSED, "C"));
	}

	@Test
	void locksAreReindexedAndConflictsReported() {
		List<Visit> visits = List.of(new Visit("A", 0, null, null, 1, true), new Visit("B", 0, null, null, null, true),
				new Visit("C", 0, null, null, 4, false), new Visit("D", 0, null, null, 2, false), Visit.simple("E"));
		FutureRoute future = FutureRoute.plan(visits, List.of("A", "B", "C", "D", "E"), EndMode.OPEN, 0);
		// C travada na 4 (2 visitadas antes) ⇒ posição 2 no futuro; D travada na 2, que já foi visitada ⇒ conflito.
		assertThat(future.remaining()).filteredOn(v -> v.id().equals("C")).first()
			.extracting(Visit::lockedPosition).isEqualTo(2);
		assertThat(future.remaining()).filteredOn(v -> v.id().equals("D")).first()
			.extracting(Visit::lockedPosition).isNull();
		assertThat(future.conflicts()).containsExactlyInAnyOrder(new ConstraintConflict(Type.LOCK_ON_SETTLED_VISIT, "A"),
				new ConstraintConflict(Type.LOCK_ON_SETTLED_POSITION, "D"));
	}

	@Test
	void matrixDependentConflictsAreDetectedBeforeOptimizing() {
		long x = TravelMatrix.UNREACHABLE;
		long[][] m = { { 0, 900, x, 50 }, { 900, 0, x, 50 }, { x, x, 0, x }, { 50, 50, x, 0 } };
		List<Visit> visits = List.of(new Visit("FAR", 0, 0, 600, 1, false, true), Visit.simple("ISLAND"),
				new Visit("NEAR", 0, 0, 600, null, false, true));
		var prepared = FutureRoute.plan(visits, List.of("FAR", "ISLAND", "NEAR"), EndMode.OPEN, 0)
			.problem(SyntheticMatrix.of(m));
		assertThat(prepared.conflicts()).containsExactlyInAnyOrder(
				new ConstraintConflict(Type.LOCK_AND_WINDOW_INCOMPATIBLE, "FAR"),
				new ConstraintConflict(Type.UNREACHABLE_VISIT, "ISLAND"));
	}

}
