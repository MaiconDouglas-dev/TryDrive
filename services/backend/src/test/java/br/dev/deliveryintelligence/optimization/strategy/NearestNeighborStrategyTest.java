package br.dev.deliveryintelligence.optimization.strategy;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.ArrayList;
import java.util.List;
import java.util.stream.IntStream;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

import br.dev.deliveryintelligence.optimization.EndMode;
import br.dev.deliveryintelligence.optimization.Objective;
import br.dev.deliveryintelligence.optimization.OptimizationProblem;
import br.dev.deliveryintelligence.optimization.RouteValidator;
import br.dev.deliveryintelligence.optimization.SyntheticMatrix;
import br.dev.deliveryintelligence.optimization.Visit;
import br.dev.deliveryintelligence.routing.TravelMatrix;

class NearestNeighborStrategyTest {

	final NearestNeighborStrategy nn = new NearestNeighborStrategy();

	@Test
	void picksTheNearestNextStopByRoadDistance() {
		// 0 → B (5) é mais perto que 0 → A (10); de B, C (3) antes de A (8).
		long[][] m = { { 0, 10, 5, 20 }, { 10, 0, 8, 6 }, { 5, 8, 0, 3 }, { 20, 6, 3, 0 } };
		var p = new OptimizationProblem(SyntheticMatrix.of(m), List.of(Visit.simple("A"), Visit.simple("B"), Visit.simple("C")),
				EndMode.OPEN, List.of("A", "B", "C"));
		assertThat(nn.sequence(p, Objective.DISTANCE)).containsExactly("B", "C", "A");
	}

	@Test
	void durationObjectiveUsesTheDurationMatrix() {
		long[][] dist = { { 0, 10, 20 }, { 10, 0, 5 }, { 20, 5, 0 } };
		long[][] dur = { { 0, 900, 60 }, { 900, 0, 30 }, { 60, 30, 0 } }; // A é perto mas lento
		var p = new OptimizationProblem(new TravelMatrix(dist, dur, "hand", true),
				List.of(Visit.simple("A"), Visit.simple("B")), EndMode.OPEN, List.of("A", "B"));
		assertThat(nn.sequence(p, Objective.DISTANCE)).containsExactly("A", "B");
		assertThat(nn.sequence(p, Objective.DURATION)).containsExactly("B", "A");
	}

	@Test
	void skipsUnreachableCandidates() {
		long x = TravelMatrix.UNREACHABLE;
		long[][] m = { { 0, 1, 50 }, { x, 0, x }, { 50, 2, 0 } }; // de A não se chega a lugar nenhum
		var p = new OptimizationProblem(SyntheticMatrix.of(m), List.of(Visit.simple("A"), Visit.simple("B")), EndMode.OPEN,
				List.of("A", "B"));
		assertThat(nn.sequence(p, Objective.DISTANCE)).containsExactly("A", "B");
		assertThat(RouteValidator.evaluate(p, List.of("A", "B")).feasible()).isFalse();
	}

	@ParameterizedTest
	@ValueSource(ints = { 10, 20, 50, 100, 200 })
	void alwaysReturnsAValidPermutationRespectingLocksAndVisitedStops(int n) {
		List<Visit> visits = new ArrayList<>();
		List<String> current = IntStream.range(0, n).mapToObj(i -> "S" + i).toList();
		for (int i = 0; i < n; i++) {
			boolean settled = i < n / 10; // as primeiras 10% já visitadas
			Integer lock = i == n - 1 ? 2 + n / 10 : null; // a última travada logo após as visitadas
			visits.add(new Visit("S" + i, 120, null, null, lock, settled));
		}
		var p = new OptimizationProblem(SyntheticMatrix.random(n + 1, n), visits, EndMode.RETURN_TO_START, current);
		List<String> seq = nn.sequence(p, Objective.DISTANCE);
		var evaluation = RouteValidator.evaluate(p, seq);
		assertThat(evaluation.violations()).isEmpty();
		assertThat(seq).hasSize(n).doesNotHaveDuplicates();
		assertThat(seq.subList(0, n / 10)).isEqualTo(current.subList(0, n / 10));
		assertThat(seq.get(1 + n / 10)).isEqualTo("S" + (n - 1));
		assertThat(nn.sequence(p, Objective.DISTANCE)).isEqualTo(seq); // determinístico
	}

	/**
	 * US-603: propriedade em 1.000 instâncias sintéticas (2 a 60 paradas, visitadas e travas aleatórias e
	 * compatíveis): todas as paradas, sem duplicatas, travas e visitadas no lugar — conferido pelo validador.
	 */
	@Test
	void propertyHoldsOnAThousandRandomInstances() {
		for (int seed = 1; seed <= 1000; seed++) {
			java.util.Random random = new java.util.Random(seed);
			int n = 2 + random.nextInt(59);
			List<String> current = new ArrayList<>(IntStream.range(0, n).mapToObj(i -> "S" + i).toList());
			java.util.Collections.shuffle(current, random);
			boolean[] settledAt = new boolean[n + 1];
			for (int pos = 1; pos <= n; pos++) {
				settledAt[pos] = random.nextInt(5) == 0;
			}
			List<Integer> freePositions = IntStream.rangeClosed(1, n).filter(pos -> !settledAt[pos]).boxed()
				.collect(java.util.stream.Collectors.toCollection(ArrayList::new));
			java.util.Collections.shuffle(freePositions, random);
			java.util.Map<String, Integer> locks = new java.util.HashMap<>();
			List<String> unsettled = IntStream.rangeClosed(1, n).filter(pos -> !settledAt[pos])
				.mapToObj(pos -> current.get(pos - 1)).collect(java.util.stream.Collectors.toCollection(ArrayList::new));
			java.util.Collections.shuffle(unsettled, random);
			int lockCount = Math.min(freePositions.size(), random.nextInt(4));
			for (int k = 0; k < lockCount; k++) {
				locks.put(unsettled.get(k), freePositions.get(k));
			}
			List<Visit> visits = new ArrayList<>();
			for (int pos = 1; pos <= n; pos++) {
				String id = current.get(pos - 1);
				visits.add(new Visit(id, random.nextInt(300), null, null, locks.get(id), settledAt[pos]));
			}
			EndMode end = EndMode.values()[random.nextInt(2) == 0 ? 0 : 2]; // RETURN_TO_START ou OPEN
			var p = new OptimizationProblem(SyntheticMatrix.random(n + 1, seed), visits, end, current);
			for (Objective objective : Objective.values()) {
				List<String> seq = nn.sequence(p, objective);
				assertThat(RouteValidator.evaluate(p, seq).violations()).as("seed %d %s", seed, objective).isEmpty();
			}
		}
	}

	@Test
	void originalOrderIsTheCurrentSequence() {
		var p = new OptimizationProblem(SyntheticMatrix.random(4, 1),
				List.of(Visit.simple("A"), Visit.simple("B"), Visit.simple("C")), EndMode.OPEN, List.of("C", "A", "B"));
		assertThat(new OriginalOrderStrategy().sequence(p, Objective.DISTANCE)).containsExactly("C", "A", "B");
	}

}
