package br.dev.deliveryintelligence.optimization;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.util.List;
import java.util.Set;

import org.junit.jupiter.api.Test;

import br.dev.deliveryintelligence.optimization.ConstraintConflict.Type;
import br.dev.deliveryintelligence.optimization.FutureRoute.CurrentPosition;
import br.dev.deliveryintelligence.optimization.FutureRoute.EndPoint;
import br.dev.deliveryintelligence.optimization.FutureRoute.EndPointRef;
import br.dev.deliveryintelligence.optimization.FutureRoute.VisitPoint;
import br.dev.deliveryintelligence.routing.TravelMatrix;

/** Reotimização: CTO REVIEW 003 item 12 e CTO REVIEW 004 Missão 2. */
class FutureRouteTest {

	static final SolverLimits LIMITS = SolverLimits.defaults();

	static Visit done(String id) {
		return new Visit(id, 60, null, null, null, true);
	}

	@Test
	void returnToStartEndsAtTheOriginalDepotNotAtTheCurrentPosition() {
		List<Visit> visits = List.of(done("A"), Visit.simple("B"), Visit.simple("C"));
		FutureRoute f = FutureRoute.plan(visits, List.of("A"), List.of("A", "B", "C"), EndMode.RETURN_TO_START, 600);
		assertThat(f.endPoint()).isEqualTo(EndPoint.ORIGINAL_START);
		assertThat(f.problemEndMode()).isEqualTo(EndMode.FIXED_END);
		assertThat(f.matrixPoints()).containsExactly(new CurrentPosition(), new VisitPoint("B"), new VisitPoint("C"),
				new EndPointRef(EndPoint.ORIGINAL_START));

		// [atual, B, C, depósito]: a volta ao depósito entra no total; voltar à posição atual não.
		long[][] m = { { 0, 100, 200, 900 }, { 100, 0, 100, 800 }, { 200, 100, 0, 700 }, { 900, 800, 700, 0 } };
		var prepared = f.problem(SyntheticMatrix.of(m));
		assertThat(prepared.problem().endNode()).isEqualTo(3);
		assertThat(RouteValidator.evaluate(prepared.problem(), List.of("B", "C")).distanceM()).isEqualTo(100 + 100 + 700);
	}

	@Test
	void fixedEndKeepsTheFixedDestination() {
		List<Visit> visits = List.of(done("A"), Visit.simple("B"));
		FutureRoute f = FutureRoute.plan(visits, List.of("A"), List.of("A", "B"), EndMode.FIXED_END, 0);
		assertThat(f.matrixPoints()).last().isEqualTo(new EndPointRef(EndPoint.FIXED_END));
		long[][] m = { { 0, 100, 500 }, { 100, 0, 300 }, { 500, 300, 0 } };
		var p = f.problem(SyntheticMatrix.of(m)).problem();
		assertThat(RouteValidator.evaluate(p, List.of("B")).distanceM()).isEqualTo(400);
	}

	@Test
	void openEndHasNoEndPoint() {
		List<Visit> visits = List.of(done("A"), Visit.simple("B"), Visit.simple("C"));
		FutureRoute f = FutureRoute.plan(visits, List.of("A"), List.of("A", "B", "C"), EndMode.OPEN, 0);
		assertThat(f.endPoint()).isEqualTo(EndPoint.NONE);
		assertThat(f.matrixPoints()).hasSize(3);
		long[][] m = { { 0, 100, 300 }, { 100, 0, 150 }, { 300, 150, 0 } };
		var p = f.problem(SyntheticMatrix.of(m)).problem();
		assertThat(p.endMode()).isEqualTo(EndMode.OPEN);
		assertThat(RouteValidator.evaluate(p, List.of("B", "C")).distanceM()).isEqualTo(250);
	}

	@Test
	void noRemainingStopsStillReturnsToTheDepot() {
		List<Visit> visits = List.of(done("A"), done("B"));
		FutureRoute f = FutureRoute.plan(visits, List.of("A", "B"), List.of("A", "B"), EndMode.RETURN_TO_START, 900);
		assertThat(f.remaining()).isEmpty();
		assertThat(f.matrixPoints()).containsExactly(new CurrentPosition(), new EndPointRef(EndPoint.ORIGINAL_START));
		var p = f.problem(SyntheticMatrix.of(new long[][] { { 0, 1200 }, { 1300, 0 } })).problem();
		OptimizationResult r = new RouteOptimizer().optimize(p, Objective.DISTANCE, LIMITS);
		assertThat(r.sequence()).isEmpty();
		assertThat(r.evaluation().distanceM()).isEqualTo(1200); // só o trecho atual → depósito
		assertThat(r.evaluation().feasible()).isTrue();
	}

	@Test
	void oneRemainingStop() {
		List<Visit> visits = List.of(done("A"), Visit.simple("B"));
		FutureRoute f = FutureRoute.plan(visits, List.of("A"), List.of("A", "B"), EndMode.RETURN_TO_START, 0);
		long[][] m = { { 0, 100, 900 }, { 100, 0, 400 }, { 900, 400, 0 } };
		OptimizationResult r = new RouteOptimizer().optimize(f.problem(SyntheticMatrix.of(m)).problem(), Objective.DISTANCE,
				LIMITS);
		assertThat(r.sequence()).containsExactly("B");
		assertThat(r.evaluation().distanceM()).isEqualTo(500);
	}

	@Test
	void stopsCompletedOutOfPlannedOrderKeepTheRealHistory() {
		// Planejado A, B, C, D; o entregador fez C e depois A.
		List<Visit> visits = List.of(done("A"), Visit.simple("B"), done("C"), new Visit("D", 0, null, null, 4, false));
		FutureRoute f = FutureRoute.plan(visits, List.of("C", "A"), List.of("A", "B", "C", "D"), EndMode.OPEN, 0);
		assertThat(f.completed()).containsExactly("C", "A"); // ordem real, não a planejada
		assertThat(f.remainingOrder()).containsExactly("B", "D");
		// D travada na 4ª posição da rota; 2 posições já foram usadas pelo histórico ⇒ 2ª da rota futura.
		assertThat(f.remaining()).filteredOn(v -> v.id().equals("D")).first().extracting(Visit::lockedPosition)
			.isEqualTo(2);
		assertThat(f.conflicts()).isEmpty();
	}

	@Test
	void historyMustMatchTheCompletedVisits() {
		List<Visit> visits = List.of(done("A"), Visit.simple("B"));
		assertThatThrownBy(() -> FutureRoute.plan(visits, List.of(), List.of("A", "B"), EndMode.OPEN, 0))
			.isInstanceOf(IllegalArgumentException.class);
	}

	@Test
	void closedHardWindowBlocksUntilAnExplicitDecision() {
		List<Visit> visits = List.of(done("A"), new Visit("B", 0, 0, 1000, null, false, true),
				new Visit("C", 0, 3600, 7200, null, false, true));
		FutureRoute pending = FutureRoute.plan(visits, List.of("A"), List.of("A", "B", "C"), EndMode.OPEN, 1800);
		assertThat(pending.remaining().get(0).windowHard()).isTrue(); // nada relaxado sozinho
		assertThat(pending.pendingDecisions()).containsExactly(new ConstraintConflict(Type.WINDOW_ALREADY_CLOSED, "B", true));
		long[][] m = { { 0, 100, 100 }, { 100, 0, 100 }, { 100, 100, 0 } };
		assertThatThrownBy(() -> pending.problem(SyntheticMatrix.of(m))).isInstanceOf(IllegalStateException.class);

		// Janela de C desloca-se pelo tempo decorrido e continua obrigatória.
		Visit c = pending.remaining().get(1);
		assertThat(c.windowStartS()).isEqualTo(1800);
		assertThat(c.windowEndS()).isEqualTo(5400);
		assertThat(c.windowHard()).isTrue();

		// aprovar OUTRA restrição da mesma parada não libera esta
		FutureRoute wrongApproval = FutureRoute.plan(visits, List.of("A"), List.of("A", "B", "C"), EndMode.OPEN, 1800,
				Set.of(new FutureRoute.Approval("B", Type.LOCK_OUT_OF_RANGE)));
		assertThat(wrongApproval.pendingDecisions()).hasSize(1);
		FutureRoute decided = FutureRoute.plan(visits, List.of("A"), List.of("A", "B", "C"), EndMode.OPEN, 1800,
				Set.of(new FutureRoute.Approval("B", Type.WINDOW_ALREADY_CLOSED)));
		assertThat(decided.pendingDecisions()).isEmpty();
		assertThat(decided.remaining().get(0).windowHard()).isFalse(); // relaxada só após decisão
		assertThat(decided.conflicts()).containsExactly(new ConstraintConflict(Type.WINDOW_ALREADY_CLOSED, "B", false));
		assertThat(decided.problem(SyntheticMatrix.of(m)).problem().size()).isEqualTo(2);
	}

	@Test
	void closedPreferredWindowIsOnlyInformative() {
		List<Visit> visits = List.of(new Visit("B", 0, 0, 1000, null, false, false));
		FutureRoute f = FutureRoute.plan(visits, List.of(), List.of("B"), EndMode.OPEN, 1800);
		assertThat(f.pendingDecisions()).isEmpty();
		assertThat(f.conflicts()).containsExactly(new ConstraintConflict(Type.PREFERRED_WINDOW_ALREADY_CLOSED, "B", false));
	}

	@Test
	void impossibleLocksBlockUntilAnExplicitDecision() {
		List<Visit> visits = List.of(new Visit("A", 0, null, null, 1, true), done("B"),
				new Visit("C", 0, null, null, 4, false), new Visit("D", 0, null, null, 2, false), Visit.simple("E"));
		FutureRoute f = FutureRoute.plan(visits, List.of("A", "B"), List.of("A", "B", "C", "D", "E"), EndMode.OPEN, 0);
		assertThat(f.remaining()).filteredOn(v -> v.id().equals("C")).first().extracting(Visit::lockedPosition)
			.isEqualTo(2);
		assertThat(f.conflicts()).containsExactlyInAnyOrder(new ConstraintConflict(Type.LOCK_ON_SETTLED_VISIT, "A", false),
				new ConstraintConflict(Type.LOCK_ON_SETTLED_POSITION, "D", true));
		assertThat(f.pendingDecisions()).extracting(ConstraintConflict::visitId).containsExactly("D");

		FutureRoute decided = FutureRoute.plan(visits, List.of("A", "B"), List.of("A", "B", "C", "D", "E"), EndMode.OPEN,
				0, Set.of(new FutureRoute.Approval("D", Type.LOCK_ON_SETTLED_POSITION)));
		assertThat(decided.pendingDecisions()).isEmpty();
		assertThat(decided.remaining()).filteredOn(v -> v.id().equals("D")).first().extracting(Visit::lockedPosition)
			.isNull();
	}

	@Test
	void matrixDependentConflictsAreDetectedBeforeOptimizing() {
		long x = TravelMatrix.UNREACHABLE;
		long[][] m = { { 0, 900, x, 50 }, { 900, 0, x, 50 }, { x, x, 0, x }, { 50, 50, x, 0 } };
		List<Visit> visits = List.of(new Visit("FAR", 0, 0, 600, 1, false, true), Visit.simple("ISLAND"),
				new Visit("NEAR", 0, 0, 600, null, false, true));
		var prepared = FutureRoute.plan(visits, List.of(), List.of("FAR", "ISLAND", "NEAR"), EndMode.OPEN, 0)
			.problem(SyntheticMatrix.of(m));
		assertThat(prepared.conflicts()).containsExactlyInAnyOrder(
				new ConstraintConflict(Type.LOCK_AND_WINDOW_INCOMPATIBLE, "FAR"),
				new ConstraintConflict(Type.UNREACHABLE_VISIT, "ISLAND"));
	}

}
