package br.dev.deliveryintelligence.optimization.strategy;

import static org.assertj.core.api.Assertions.assertThat;

import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.Random;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.EnumSource;

import br.dev.deliveryintelligence.optimization.EndMode;
import br.dev.deliveryintelligence.optimization.Objective;
import br.dev.deliveryintelligence.optimization.OptimizationProblem;
import br.dev.deliveryintelligence.optimization.RouteEvaluation;
import br.dev.deliveryintelligence.optimization.RouteValidator;
import br.dev.deliveryintelligence.optimization.SolverLimits;
import br.dev.deliveryintelligence.optimization.SyntheticMatrix;
import br.dev.deliveryintelligence.optimization.Visit;
import br.dev.deliveryintelligence.routing.TravelMatrix;

/**
 * CTO REVIEW 004, Missão 1: o objetivo do OR-Tools tem de ser exatamente a pontuação usada na escolha final
 * (deslocamento + atendimento + espera + atraso em preferências × penalidade, ou distância + atraso × penalidade).
 * O modelo anterior somava custo de arco (deslocamento + atendimento) E custo de span (deslocamento + atendimento +
 * espera): contava deslocamento duas vezes e espera uma.
 */
class OrToolsObjectiveRegressionTest {

	static final SolverLimits LIMITS = SolverLimits.defaults();

	static final Duration FAST = Duration.ofMillis(800);

	final OrToolsSolver solver = new OrToolsSolver();

	/**
	 * Ordem A→B: deslocamento 200 s, mas chega em A em 50 s e espera 150 s (janela abre em 200 s) ⇒ duração 350 s.
	 * Ordem B→A: deslocamento 300 s, sem espera ⇒ duração 300 s. Quem minimiza deslocamento NÃO minimiza duração.
	 * Contando deslocamento duas vezes, A→B (2·200+150 = 550) "ganha" de B→A (2·300 = 600): é o erro.
	 */
	@Test
	void durationCountsWaitingOnceAndTravelOnce() {
		long[][] t = { { 0, 50, 100 }, { 100, 0, 50 }, { 100, 100, 0 } };
		List<Visit> vs = List.of(new Visit("A", 0, 200, 10_000, null, false, true), new Visit("B", 0, null, null, null, false));
		var p = new OptimizationProblem(SyntheticMatrix.of(t), vs, EndMode.RETURN_TO_START, List.of("A", "B"));

		assertThat(RouteValidator.evaluate(p, List.of("A", "B")).totalDurationS()).isEqualTo(350);
		assertThat(RouteValidator.evaluate(p, List.of("B", "A")).totalDurationS()).isEqualTo(300);
		assertThat(solver.solve(p, Objective.DURATION, LIMITS, FAST).sequence()).containsExactly("B", "A");
	}

	/** Mesmo contra a força bruta, com janelas obrigatórias, preferências, espera e atendimento. */
	@ParameterizedTest
	@EnumSource(EndMode.class)
	void matchesBruteForceScoreWithWaitingAndPreferences(EndMode end) {
		int matched = 0;
		for (long seed = 1; seed <= 6; seed++) {
			OptimizationProblem p = windowed(6, seed, end);
			long exact = bruteForceScore(p, Objective.DURATION);
			if (exact == Long.MAX_VALUE) {
				continue; // instância sem rota viável
			}
			var outcome = solver.solve(p, Objective.DURATION, LIMITS, FAST);
			assertThat(outcome.sequence()).as("seed %d %s", seed, end).isNotNull();
			assertThat(score(RouteValidator.evaluate(p, outcome.sequence()), Objective.DURATION)).as("seed %d %s", seed, end)
				.isEqualTo(exact);
			matched++;
		}
		assertThat(matched).isGreaterThanOrEqualTo(3);
	}

	@Test
	void distanceObjectiveAlsoMatchesBruteForceWithPreferences() {
		for (long seed = 11; seed <= 14; seed++) {
			OptimizationProblem p = windowed(6, seed, EndMode.RETURN_TO_START);
			long exact = bruteForceScore(p, Objective.DISTANCE);
			if (exact == Long.MAX_VALUE) {
				continue;
			}
			var outcome = solver.solve(p, Objective.DISTANCE, LIMITS, FAST);
			assertThat(score(RouteValidator.evaluate(p, outcome.sequence()), Objective.DISTANCE)).as("seed %d", seed)
				.isEqualTo(exact);
		}
	}

	/** Janelas que abrem tarde (forçam espera), algumas obrigatórias largas, algumas preferências. */
	static OptimizationProblem windowed(int n, long seed, EndMode end) {
		Random r = new Random(seed);
		int size = n + 1 + (end == EndMode.FIXED_END ? 1 : 0);
		TravelMatrix m = SyntheticMatrix.random(size, seed);
		List<Visit> vs = new ArrayList<>();
		for (int i = 0; i < n; i++) {
			int service = 60 + r.nextInt(240);
			int kind = r.nextInt(3);
			if (kind == 0) {
				int start = 600 + r.nextInt(3000);
				vs.add(new Visit("S" + i, service, start, start + 20_000, null, false, true));
			}
			else if (kind == 1) {
				int start = r.nextInt(2000);
				vs.add(new Visit("S" + i, service, start, start + 900, null, false, false));
			}
			else {
				vs.add(new Visit("S" + i, service, null, null, null, false));
			}
		}
		return new OptimizationProblem(m, vs, end, vs.stream().map(Visit::id).toList());
	}

	static long score(RouteEvaluation e, Objective objective) {
		return e.objectiveValue(objective) + e.lateS() * LIMITS.softWindowPenaltyPerSecond();
	}

	static long bruteForceScore(OptimizationProblem p, Objective objective) {
		long[] best = { Long.MAX_VALUE };
		OrToolsSolverTest.permute(new ArrayList<>(p.currentSequence()), 0, seq -> {
			RouteEvaluation e = RouteValidator.evaluate(p, seq);
			if (e.hardViolations().isEmpty()) {
				best[0] = Math.min(best[0], score(e, objective));
			}
		});
		return best[0];
	}

}
