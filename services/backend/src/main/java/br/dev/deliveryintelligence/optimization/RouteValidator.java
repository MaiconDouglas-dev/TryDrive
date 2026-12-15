package br.dev.deliveryintelligence.optimization;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

import br.dev.deliveryintelligence.optimization.RouteEvaluation.Leg;
import br.dev.deliveryintelligence.optimization.RouteEvaluation.Violation;
import br.dev.deliveryintelligence.optimization.RouteEvaluation.Violation.Type;

/**
 * Validador independente (ADR-0005): confere cobertura, duplicatas, travas, paradas visitadas, trechos sem caminho e
 * janelas, e recalcula os totais só a partir da matriz. Nunca confia no que a estratégia diz de si mesma.
 */
public final class RouteValidator {

	private static final long UNREACHABLE = br.dev.deliveryintelligence.routing.TravelMatrix.UNREACHABLE;

	private RouteValidator() {
	}

	public static RouteEvaluation evaluate(OptimizationProblem problem, List<String> sequence) {
		List<Violation> violations = new ArrayList<>();
		Map<String, Visit> visits = problem.visitById();
		Set<String> seen = new HashSet<>();
		List<String> valid = new ArrayList<>();
		for (String id : sequence) {
			if (!visits.containsKey(id)) {
				violations.add(new Violation(Type.UNKNOWN_VISIT, id));
			}
			else if (!seen.add(id)) {
				violations.add(new Violation(Type.DUPLICATE_VISIT, id));
			}
			else {
				valid.add(id);
			}
		}
		visits.keySet().stream().filter(id -> !seen.contains(id)).sorted()
			.forEach(id -> violations.add(new Violation(Type.MISSING_VISIT, id)));

		Map<String, Integer> currentPosition = new HashMap<>();
		for (int i = 0; i < problem.currentSequence().size(); i++) {
			currentPosition.put(problem.currentSequence().get(i), i + 1);
		}
		for (int i = 0; i < valid.size(); i++) {
			Visit v = visits.get(valid.get(i));
			int position = i + 1;
			if (v.lockedPosition() != null && v.lockedPosition() != position) {
				violations.add(new Violation(Type.LOCK_VIOLATED, v.id()));
			}
			if (v.settled() && currentPosition.get(v.id()) != position) {
				violations.add(new Violation(Type.SETTLED_MOVED, v.id()));
			}
		}

		// Percurso: partida → visitas → fim (se houver). Espera até o início da janela; chegar depois do fim viola.
		List<Leg> legs = new ArrayList<>();
		long distance = 0;
		long travel = 0;
		long wait = 0;
		long service = 0;
		long clock = 0;
		long late = 0;
		int previous = 0;
		Map<String, Integer> index = problem.indexById();
		for (String id : valid) {
			int node = index.get(id) + 1;
			Visit v = visits.get(id);
			if (!problem.matrix().reachable(previous, node)) {
				violations.add(new Violation(Type.UNREACHABLE_LEG, id));
				legs.add(new Leg(previous, node, UNREACHABLE, UNREACHABLE, clock));
			}
			else {
				long d = problem.matrix().distance(previous, node);
				long t = problem.matrix().duration(previous, node);
				distance += d;
				travel += t;
				clock += t;
				legs.add(new Leg(previous, node, d, t, clock));
			}
			if (v.hasWindow()) {
				if (clock < v.windowStartS()) {
					wait += v.windowStartS() - clock;
					clock = v.windowStartS();
				}
				else if (clock > v.windowEndS()) {
					if (v.windowHard()) {
						violations.add(new Violation(Type.TIME_WINDOW_MISSED, id));
					}
					else {
						violations.add(new Violation(Type.PREFERRED_WINDOW_MISSED, id));
						late += clock - v.windowEndS();
					}
				}
			}
			service += v.serviceTimeS();
			clock += v.serviceTimeS();
			previous = node;
		}
		int end = problem.endNode(); // -1 = OPEN: termina na última visita
		if (end >= 0) {
			if (!problem.matrix().reachable(previous, end)) {
				violations.add(new Violation(Type.UNREACHABLE_LEG, "END"));
				legs.add(new Leg(previous, end, UNREACHABLE, UNREACHABLE, clock));
			}
			else {
				long d = problem.matrix().distance(previous, end);
				long t = problem.matrix().duration(previous, end);
				distance += d;
				travel += t;
				clock += t;
				legs.add(new Leg(previous, end, d, t, clock));
			}
		}
		boolean feasible = violations.stream().noneMatch(v -> v.kind() == Violation.Kind.HARD);
		return new RouteEvaluation(feasible, List.copyOf(violations), distance, travel, wait, service,
				travel + wait + service, late, List.copyOf(legs));
	}

}
