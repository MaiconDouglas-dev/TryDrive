package br.dev.deliveryintelligence.optimization;

import java.util.List;

/**
 * Resultado de uma otimização: a solução escolhida e todas as candidatas avaliadas sobre a MESMA matriz e o MESMO
 * objetivo, para comparação honesta.
 *
 * @param gainOverOriginalPct redução do objetivo sobre a ordem original (null se alguma das duas é inviável)
 * @param gainOverNearestNeighborPct idem sobre o vizinho mais próximo
 */
public record OptimizationResult(Objective objective, String chosenStrategy, List<String> sequence,
		SolutionQuality quality, RouteEvaluation evaluation, List<Candidate> candidates, Double gainOverOriginalPct,
		Double gainOverNearestNeighborPct) {

	/**
	 * @param score objetivo + penalidade por atraso em janelas de preferência
	 * @param solverStatus status do OR-Tools (null para baselines)
	 */
	public record Candidate(String strategy, List<String> sequence, RouteEvaluation evaluation, long score,
			long solveMillis, String solverStatus) {
	}

}
