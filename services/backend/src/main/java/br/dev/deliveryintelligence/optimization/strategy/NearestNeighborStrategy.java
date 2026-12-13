package br.dev.deliveryintelligence.optimization.strategy;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

import br.dev.deliveryintelligence.optimization.Objective;
import br.dev.deliveryintelligence.optimization.OptimizationProblem;
import br.dev.deliveryintelligence.optimization.SequenceStrategy;
import br.dev.deliveryintelligence.optimization.Visit;
import br.dev.deliveryintelligence.routing.TravelMatrix;

/**
 * Baseline 2 (ADR-0005): vizinho mais próximo pela matriz viária (nunca linha reta). Respeita travas e paradas
 * visitadas nas posições fixas; preenche as livres escolhendo o próximo mais perto do anterior. Ignora janelas (o
 * validador aponta as perdidas). Determinístico: empate vai para a ordem atual.
 */
public final class NearestNeighborStrategy implements SequenceStrategy {

	@Override
	public String name() {
		return "NEAREST_NEIGHBOR";
	}

	@Override
	public List<String> sequence(OptimizationProblem problem, Objective objective) {
		int n = problem.size();
		Map<String, Visit> visits = problem.visitById();
		Map<String, Integer> index = problem.indexById();
		Map<Integer, String> fixed = new HashMap<>();
		for (int i = 0; i < n; i++) {
			String id = problem.currentSequence().get(i);
			Visit v = visits.get(id);
			if (v.settled()) {
				fixed.put(i + 1, id);
			}
		}
		for (Visit v : problem.visits()) {
			if (v.lockedPosition() != null) {
				fixed.putIfAbsent(v.lockedPosition(), v.id());
			}
		}
		Set<String> free = new LinkedHashSet<>(problem.currentSequence());
		free.removeAll(fixed.values());

		TravelMatrix m = problem.matrix();
		List<String> result = new ArrayList<>(n);
		int previous = 0;
		for (int position = 1; position <= n; position++) {
			String chosen = fixed.get(position);
			if (chosen == null) {
				long best = Long.MAX_VALUE;
				for (String candidate : free) {
					int node = index.get(candidate) + 1;
					if (!m.reachable(previous, node)) {
						continue;
					}
					long cost = objective == Objective.DURATION ? m.duration(previous, node) : m.distance(previous, node);
					if (cost < best) {
						best = cost;
						chosen = candidate;
					}
				}
				if (chosen == null) { // nada alcançável: segue a ordem atual e o validador acusa
					chosen = free.iterator().next();
				}
				free.remove(chosen);
			}
			result.add(chosen);
			previous = index.get(chosen) + 1;
		}
		return result;
	}

}
