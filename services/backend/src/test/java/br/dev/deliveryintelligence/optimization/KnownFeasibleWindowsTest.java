package br.dev.deliveryintelligence.optimization;

import static org.assertj.core.api.Assertions.assertThat;

import java.time.Duration;

import org.junit.jupiter.api.Test;

import br.dev.deliveryintelligence.optimization.OptimizationBenchmark.Run;
import br.dev.deliveryintelligence.optimization.OptimizationBenchmark.Scenario;
import br.dev.deliveryintelligence.optimization.strategy.OrToolsSolver;

/**
 * CTO REVIEW 004: janelas obrigatórias em instâncias com solução viável CONHECIDA (certificado). O padrão do solver
 * tem de achar rota viável onde ela existe; antes da mudança (limite rígido + PATH_CHEAPEST_ARC) não achava nem com
 * 20 paradas. Tamanhos 100 e 200 ficam no benchmark sob demanda (levam 10–20 s cada).
 */
class KnownFeasibleWindowsTest {

	@Test
	void defaultSolverFindsAFeasibleRouteWhenOneIsKnownToExist() {
		for (int n : new int[] { 20, 50 }) {
			OptimizationProblem p = OptimizationBenchmark
				.problem(new Run("sintética", Scenario.JANELAS_VIAVEIS, Objective.DURATION, n), null);
			long certificate = OptimizationBenchmark.certificateDuration(p); // confere que o certificado é viável
			var outcome = new OrToolsSolver().solve(p, Objective.DURATION, SolverLimits.defaults(), Duration.ofSeconds(2));
			RouteEvaluation e = RouteValidator.evaluate(p, outcome.sequence());
			assertThat(e.hardViolations()).as("%d paradas", n).isEmpty();
			assertThat(e.totalDurationS()).as("%d paradas", n).isLessThanOrEqualTo(certificate);
		}
	}

}
