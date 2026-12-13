package br.dev.deliveryintelligence.optimization.strategy;

import java.util.List;

import br.dev.deliveryintelligence.optimization.Objective;
import br.dev.deliveryintelligence.optimization.OptimizationProblem;
import br.dev.deliveryintelligence.optimization.SequenceStrategy;

/** Baseline 1 (ADR-0005): a ordem atual, sem mudar nada. Referência mínima para medir ganho. */
public final class OriginalOrderStrategy implements SequenceStrategy {

	@Override
	public String name() {
		return "ORIGINAL_ORDER";
	}

	@Override
	public List<String> sequence(OptimizationProblem problem, Objective objective) {
		return problem.currentSequence();
	}

}
