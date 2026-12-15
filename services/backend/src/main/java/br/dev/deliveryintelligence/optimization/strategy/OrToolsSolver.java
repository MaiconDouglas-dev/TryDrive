package br.dev.deliveryintelligence.optimization.strategy;

import java.time.Duration;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.function.LongBinaryOperator;

import com.google.ortools.Loader;
import com.google.ortools.constraintsolver.Assignment;
import com.google.ortools.constraintsolver.FirstSolutionStrategy;
import com.google.ortools.constraintsolver.LocalSearchMetaheuristic;
import com.google.ortools.constraintsolver.RoutingDimension;
import com.google.ortools.constraintsolver.RoutingIndexManager;
import com.google.ortools.constraintsolver.RoutingModel;
import com.google.ortools.constraintsolver.RoutingSearchParameters;
import com.google.ortools.constraintsolver.RoutingSearchStatus;
import com.google.ortools.constraintsolver.main;

import br.dev.deliveryintelligence.optimization.EndMode;
import br.dev.deliveryintelligence.optimization.Objective;
import br.dev.deliveryintelligence.optimization.OptimizationProblem;
import br.dev.deliveryintelligence.optimization.SolverLimits;
import br.dev.deliveryintelligence.optimization.Visit;
import br.dev.deliveryintelligence.routing.TravelMatrix;

/**
 * Google OR-Tools 9.15 (ADR-0005; modelo em docs/architecture/OPTIMIZATION_PLAN.md):
 * <ul>
 * <li>retorno à origem: início e fim no nó 0; destino fixo: fim no último nó da matriz; destino aberto: nó fictício de
 * fim com custo 0 a partir de qualquer visita;</li>
 * <li>trecho inalcançável: arco removido do domínio ({@code nextVar.removeValue}), nunca custo inventado;</li>
 * <li>dimensão {@code Time} (deslocamento + atendimento do nó de origem, com folga = espera): janela obrigatória =
 * faixa rígida; janela de preferência = limite superior suave com penalidade por segundo;</li>
 * <li>trava e parada já visitada: dimensão contadora {@code Position} com valor fixo;</li>
 * <li>busca {@code PATH_CHEAPEST_ARC} + {@code GUIDED_LOCAL_SEARCH} com limite de tempo.</li>
 * </ul>
 * Não avalia a própria solução: quem decide é o {@code RouteValidator}.
 */
public class OrToolsSolver {

	public static final String NAME = "OR_TOOLS";

	private static final long UNREACHABLE_COST = 1_000_000_000L;

	/** Resultado bruto: sequência (null se o solver não achou nenhuma) e status do OR-Tools. */
	public record Outcome(List<String> sequence, RoutingSearchStatus.Value status, long solveMillis) {

		public boolean provenOptimal() {
			return status == RoutingSearchStatus.Value.ROUTING_OPTIMAL;
		}
	}

	private static final class NativeHolder {

		static {
			Loader.loadNativeLibraries();
		}

		static void ensureLoaded() {
			// carregar a classe executa o bloco estático uma vez
		}

	}

	public Outcome solve(OptimizationProblem problem, Objective objective, SolverLimits limits) {
		return solve(problem, objective, limits, limits.timeFor(problem.size()));
	}

	public Outcome solve(OptimizationProblem problem, Objective objective, SolverLimits limits, Duration timeLimit) {
		NativeHolder.ensureLoaded();
		long started = System.nanoTime();
		int n = problem.size();
		if (n == 0) {
			return new Outcome(List.of(), RoutingSearchStatus.Value.ROUTING_OPTIMAL, 0);
		}
		TravelMatrix m = problem.matrix();
		List<Visit> visits = problem.visits();
		EndMode endMode = problem.endMode();
		int endNode = endMode == EndMode.RETURN_TO_START ? 0 : n + 1; // fixo: último da matriz; aberto: fictício
		int nodes = endMode == EndMode.RETURN_TO_START ? n + 1 : n + 2;
		boolean dummyEnd = endMode == EndMode.OPEN;

		RoutingIndexManager manager = new RoutingIndexManager(nodes, 1, new int[] { 0 }, new int[] { endNode });
		RoutingModel routing = new RoutingModel(manager);

		LongBinaryOperator distance = (fromIndex, toIndex) -> arc(m.distanceMeters(), manager.indexToNode(fromIndex),
				manager.indexToNode(toIndex), dummyEnd, endNode, UNREACHABLE_COST);
		LongBinaryOperator time = (fromIndex, toIndex) -> {
			int from = manager.indexToNode(fromIndex);
			long service = from >= 1 && from <= n ? visits.get(from - 1).serviceTimeS() : 0;
			return service + arc(m.durationSeconds(), from, manager.indexToNode(toIndex), dummyEnd, endNode,
					limits.horizonS() + 1);
		};
		int distanceCallback = routing.registerTransitCallback(distance);
		int timeCallback = routing.registerTransitCallback(time);
		routing.setArcCostEvaluatorOfAllVehicles(objective == Objective.DISTANCE ? distanceCallback : timeCallback);

		boolean anyWindow = visits.stream().anyMatch(Visit::hasWindow);
		if (objective == Objective.DURATION || anyWindow) {
			routing.addDimension(timeCallback, limits.horizonS(), limits.horizonS(), true, "Time");
			RoutingDimension timeDimension = routing.getMutableDimension("Time");
			if (objective == Objective.DURATION) {
				// duração total = deslocamento + atendimento + espera; o span do veículo mede exatamente isso
				timeDimension.setSpanCostCoefficientForAllVehicles(1);
			}
			for (int i = 0; i < n; i++) {
				Visit v = visits.get(i);
				if (!v.hasWindow()) {
					continue;
				}
				long index = manager.nodeToIndex(i + 1);
				timeDimension.cumulVar(index).setMin(v.windowStartS()); // chegar cedo = esperar (folga)
				if (v.windowHard()) {
					timeDimension.cumulVar(index).setMax(v.windowEndS());
				}
				else {
					timeDimension.setCumulVarSoftUpperBound(index, v.windowEndS(), limits.softWindowPenaltyPerSecond());
				}
			}
		}

		Map<Integer, Integer> fixedPositions = fixedPositions(problem);
		if (!fixedPositions.isEmpty()) {
			routing.addConstantDimension(1, nodes + 1, true, "Position");
			RoutingDimension position = routing.getMutableDimension("Position");
			fixedPositions.forEach((node, pos) -> position.cumulVar(manager.nodeToIndex(node)).setValue(pos));
		}

		// Trechos inalcançáveis saem do domínio de "próximo": o solver nunca os usa.
		int matrixNodes = m.size();
		for (int from = 0; from < matrixNodes; from++) {
			if (endMode == EndMode.FIXED_END && from == endNode) {
				continue;
			}
			long fromIndex = from == 0 ? routing.start(0) : manager.nodeToIndex(from);
			for (int to = 0; to < matrixNodes; to++) {
				if (from == to || m.reachable(from, to)) {
					continue;
				}
				boolean toEnd = to == endNode && !dummyEnd;
				if (to == 0 && !toEnd) {
					continue; // ninguém volta à partida, exceto como fim
				}
				routing.nextVar(fromIndex).removeValue(toEnd ? routing.end(0) : manager.nodeToIndex(to));
			}
		}

		RoutingSearchParameters parameters = main.defaultRoutingSearchParameters().toBuilder()
			.setFirstSolutionStrategy(FirstSolutionStrategy.Value.PATH_CHEAPEST_ARC)
			.setLocalSearchMetaheuristic(LocalSearchMetaheuristic.Value.GUIDED_LOCAL_SEARCH)
			.setTimeLimit(com.google.protobuf.Duration.newBuilder()
				.setSeconds(timeLimit.getSeconds())
				.setNanos(timeLimit.getNano()))
			.build();
		Assignment solution = routing.solveWithParameters(parameters);
		RoutingSearchStatus.Value status = routing.status();
		long millis = (System.nanoTime() - started) / 1_000_000;
		if (solution == null) {
			return new Outcome(null, status, millis);
		}
		List<String> sequence = new ArrayList<>(n);
		long index = solution.value(routing.nextVar(routing.start(0)));
		while (!routing.isEnd(index)) {
			int node = manager.indexToNode(index);
			sequence.add(visits.get(node - 1).id());
			index = solution.value(routing.nextVar(index));
		}
		return new Outcome(List.copyOf(sequence), status, millis);
	}

	/** Paradas visitadas ficam na posição atual; travadas, na posição travada. Nó da matriz → posição 1..n. */
	private static Map<Integer, Integer> fixedPositions(OptimizationProblem problem) {
		Map<String, Integer> index = problem.indexById();
		Map<Integer, Integer> fixed = new HashMap<>();
		for (int pos = 1; pos <= problem.size(); pos++) {
			String id = problem.currentSequence().get(pos - 1);
			if (problem.visitById().get(id).settled()) {
				fixed.put(index.get(id) + 1, pos);
			}
		}
		for (Visit v : problem.visits()) {
			if (v.lockedPosition() != null) {
				fixed.putIfAbsent(index.get(v.id()) + 1, v.lockedPosition());
			}
		}
		return fixed;
	}

	private static long arc(long[][] values, int from, int to, boolean dummyEnd, int endNode, long unreachable) {
		if (dummyEnd && (to == endNode || from == endNode)) {
			return 0;
		}
		long v = values[from][to];
		return v == TravelMatrix.UNREACHABLE ? unreachable : v;
	}

}
