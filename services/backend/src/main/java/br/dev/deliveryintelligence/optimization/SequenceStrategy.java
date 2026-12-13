package br.dev.deliveryintelligence.optimization;

import java.util.List;

/** Uma forma de ordenar as visitas. O resultado sempre passa pelo {@link RouteValidator}. */
public interface SequenceStrategy {

	String name();

	List<String> sequence(OptimizationProblem problem, Objective objective);

}
