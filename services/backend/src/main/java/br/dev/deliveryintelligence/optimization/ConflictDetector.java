package br.dev.deliveryintelligence.optimization;

import java.util.ArrayList;
import java.util.List;

/**
 * Verificações baratas antes de otimizar (OPTIMIZATION_PLAN.md §7). Não é prova de inviabilidade completa — o validador
 * continua sendo o juiz —, mas aponta cedo o que não tem como dar certo.
 */
public final class ConflictDetector {

	private ConflictDetector() {
	}

	public static List<ConstraintConflict> check(OptimizationProblem problem) {
		List<ConstraintConflict> conflicts = new ArrayList<>();
		var m = problem.matrix();
		var index = problem.indexById();
		for (Visit v : problem.visits()) {
			int node = index.get(v.id()) + 1;
			boolean reachableFromAnywhere = false;
			int end = problem.endMode() == EndMode.FIXED_END ? problem.endNode() : -1;
			for (int from = 0; from < m.size(); from++) {
				if (from != node && from != end && m.reachable(from, node)) { // ninguém sai do destino fixo
					reachableFromAnywhere = true;
					break;
				}
			}
			if (!reachableFromAnywhere) {
				conflicts.add(new ConstraintConflict(ConstraintConflict.Type.UNREACHABLE_VISIT, v.id()));
				continue;
			}
			if (v.hasWindow() && v.windowHard() && m.reachable(0, node)) {
				long direct = m.duration(0, node);
				if (direct > v.windowEndS()) {
					conflicts.add(new ConstraintConflict(
							v.lockedPosition() != null && v.lockedPosition() == 1
									? ConstraintConflict.Type.LOCK_AND_WINDOW_INCOMPATIBLE
									: ConstraintConflict.Type.HARD_WINDOW_UNREACHABLE_IN_TIME,
							v.id()));
				}
			}
		}
		return conflicts;
	}

}
