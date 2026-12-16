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
 * <li>dimensão {@code Time} (deslocamento + atendimento do nó de origem, com folga = espera): início da janela é sempre
 * rígido (chegar cedo = esperar); fim da janela obrigatória = penalidade altíssima na BUSCA (padrão) ou limite rígido;
 * fim da janela de preferência = penalidade por segundo. Atraso em janela obrigatória na resposta é sempre violação
 * HARD no {@code RouteValidator};</li>
 * <li>trava e parada já visitada: dimensão contadora {@code Position} com valor fixo;</li>
 * <li>objetivo = a mesma pontuação do {@code RouteOptimizer}: DURATION = deslocamento + atendimento (arco) + espera
 * (custo da folga) + atraso em preferências × penalidade; DISTANCE = distância (arco) + atraso × penalidade;</li>
 * <li>busca {@code PATH_CHEAPEST_ARC} + {@code GUIDED_LOCAL_SEARCH} com limite de tempo.</li>
 * </ul>
 * Não avalia a própria solução: quem decide é o {@code RouteValidator}.
 */
public class OrToolsSolver {

	public static final String NAME = "OR_TOOLS";

	private final FirstSolutionStrategy.Value firstSolution;

	private final FirstSolutionStrategy.Value firstSolutionWithHardWindows;

	/**
	 * Busca com janela obrigatória como penalidade altíssima por segundo de atraso, em vez de limite rígido. Só muda
	 * como o solver procura: a resposta continua julgada pelo RouteValidator, que marca qualquer atraso em janela
	 * obrigatória como violação HARD (rota inviável). Nada é relaxado na resposta.
	 */
	private final long hardWindowSearchPenalty;

	/**
	 * Penalidade padrão por segundo de atraso em janela obrigatória durante a busca. Experimento da CTO REVIEW 004
	 * (instâncias com solução viável conhecida, 20–200 paradas): com limite rígido o solver não achou nenhuma rota a
	 * partir de 100 paradas (e nem com 20, usando PATH_CHEAPEST_ARC); com esta penalidade achou rota viável em todos
	 * os tamanhos. 100.000/s supera qualquer ganho de deslocamento possível num horizonte de 48 h.
	 */
	public static final long DEFAULT_HARD_WINDOW_SEARCH_PENALTY = 100_000;

	public OrToolsSolver() {
		this(FirstSolutionStrategy.Value.PATH_CHEAPEST_ARC, FirstSolutionStrategy.Value.PATH_CHEAPEST_ARC,
				DEFAULT_HARD_WINDOW_SEARCH_PENALTY);
	}

	/**
	 * @param hardWindowSearchPenalty 0 = janela obrigatória como limite rígido no modelo; &gt; 0 = penalidade por segundo
	 * de atraso durante a busca (a resposta continua validada como obrigatória)
	 */
	public OrToolsSolver(FirstSolutionStrategy.Value firstSolution, FirstSolutionStrategy.Value firstSolutionWithHardWindows,
			long hardWindowSearchPenalty) {
		this.firstSolution = firstSolution;
		this.firstSolutionWithHardWindows = firstSolutionWithHardWindows;
		this.hardWindowSearchPenalty = hardWindowSearchPenalty;
	}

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
		return solve(problem, objective, limits, timeLimit, null);
	}

	/**
	 * {@code stop} (opcional) vira um limite customizado do solver ({@code Solver.makeCustomLimit}), consultado durante a
	 * busca: cancelar interrompe o OR-Tools em vez de esperar o limite de tempo.
	 */
	public Outcome solve(OptimizationProblem problem, Objective objective, SolverLimits limits, Duration timeLimit,
			java.util.function.BooleanSupplier stop) {
		NativeHolder.ensureLoaded();
		long started = System.nanoTime();
		int n = problem.size();
		if (n == 0) {
			return new Outcome(List.of(), RoutingSearchStatus.Value.ROUTING_OPTIMAL, 0);
		}
		EndMode endMode = problem.endMode();
		int endNode = endMode == EndMode.RETURN_TO_START ? 0 : n + 1; // fixo: último da matriz; aberto: fictício
		int nodes = endMode == EndMode.RETURN_TO_START ? n + 1 : n + 2;

		RoutingIndexManager manager = new RoutingIndexManager(nodes, 1, new int[] { 0 }, new int[] { endNode });
		RoutingModel routing = new RoutingModel(manager);
		try {
			return solveModel(problem, objective, limits, timeLimit, started, manager, routing, n, nodes, endNode, endMode,
					stop);
		}
		catch (Exception e) {
			// O JNI lança Solver.FailException (checada, sem declarar) quando uma restrição é contraditória já na
			// montagem (ex.: janela que começa depois do horizonte): o modelo não tem solução. Vira "sem solução",
			// nunca erro do servidor (CTO REVIEW 004, Missão 3). Qualquer outra exceção segue adiante.
			if (e instanceof com.google.ortools.constraintsolver.Solver.FailException) {
				return new Outcome(null, RoutingSearchStatus.Value.ROUTING_INFEASIBLE,
						(System.nanoTime() - started) / 1_000_000);
			}
			if (e instanceof RuntimeException runtime) {
				throw runtime;
			}
			throw new IllegalStateException("Falha inesperada no OR-Tools", e);
		}
		finally {
			// Objetos SWIG donos de memória nativa: sem delete() explícito ela só volta quando o finalizer do GC roda
			// (CTO REVIEW 004, Missão 3: RSS 174 → 763 MB em 300 resoluções). A Assignment pertence ao modelo e
			// já foi lida; o modelo referencia o gerenciador, então é liberado primeiro.
			routing.delete();
			manager.delete();
		}
	}

	private Outcome solveModel(OptimizationProblem problem, Objective objective, SolverLimits limits, Duration timeLimit,
			long started, RoutingIndexManager manager, RoutingModel routing, int n, int nodes, int endNode,
			EndMode endMode, java.util.function.BooleanSupplier stop) {
		TravelMatrix m = problem.matrix();
		List<Visit> visits = problem.visits();
		boolean dummyEnd = endMode == EndMode.OPEN;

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
				// Duração total = deslocamento + atendimento (custo do arco, timeCallback) + espera (folga da dimensão).
				// Custo de span aqui contaria deslocamento e atendimento duas vezes (CTO REVIEW 004). Com início fixo em
				// 0, arco + folga = exatamente RouteEvaluation.totalDurationS.
				timeDimension.SetSlackCostCoefficientForAllVehicles(1);
			}
			for (int i = 0; i < n; i++) {
				Visit v = visits.get(i);
				if (!v.hasWindow()) {
					continue;
				}
				long index = manager.nodeToIndex(i + 1);
				timeDimension.cumulVar(index).setMin(v.windowStartS()); // chegar cedo = esperar (folga)
				if (v.windowHard() && hardWindowSearchPenalty == 0) {
					timeDimension.cumulVar(index).setMax(v.windowEndS());
				}
				else if (v.windowHard()) {
					timeDimension.setCumulVarSoftUpperBound(index, v.windowEndS(), hardWindowSearchPenalty);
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
			.setFirstSolutionStrategy(
					visits.stream().anyMatch(v -> v.hasWindow() && v.windowHard()) ? firstSolutionWithHardWindows
							: firstSolution)
			.setLocalSearchMetaheuristic(LocalSearchMetaheuristic.Value.GUIDED_LOCAL_SEARCH)
			.setTimeLimit(com.google.protobuf.Duration.newBuilder()
				.setSeconds(timeLimit.getSeconds())
				.setNanos(timeLimit.getNano()))
			.build();
		if (stop != null) {
			routing.addSearchMonitor(routing.solver().makeCustomLimit(stop));
		}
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
