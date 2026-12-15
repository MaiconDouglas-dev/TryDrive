package br.dev.deliveryintelligence.routes.planning;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import br.dev.deliveryintelligence.optimization.OptimizationProblem;
import br.dev.deliveryintelligence.optimization.OptimizationResult;
import br.dev.deliveryintelligence.optimization.RouteEvaluation;
import br.dev.deliveryintelligence.optimization.Visit;
import br.dev.deliveryintelligence.routes.planning.OptimizationModel.Baseline;
import br.dev.deliveryintelligence.routes.planning.OptimizationModel.Conflict;
import br.dev.deliveryintelligence.routes.planning.OptimizationModel.Explanation;
import br.dev.deliveryintelligence.routes.planning.OptimizationModel.Geometry;
import br.dev.deliveryintelligence.routes.planning.OptimizationModel.Metrics;
import br.dev.deliveryintelligence.routes.planning.OptimizationModel.Move;
import br.dev.deliveryintelligence.routes.planning.OptimizationModel.Proposal;
import br.dev.deliveryintelligence.routes.planning.OptimizationModel.Savings;
import br.dev.deliveryintelligence.routes.planning.OptimizationModel.Timings;
import br.dev.deliveryintelligence.routes.planning.OptimizationModel.Violation;

/**
 * Monta a proposta e a explicação a partir do resultado JÁ VALIDADO (CTO REVIEW 005, Missão 9). Nada é estimado nem
 * gerado por IA: números vêm do {@code RouteValidator} sobre a mesma matriz. Economia física (contra a ordem atual) é
 * separada da melhoria de pontuação (que inclui penalidades de preferência).
 */
final class ProposalBuilder {

	static final List<String> DISCLAIMERS = List.of("DURATIONS_ARE_ESTIMATES_WITHOUT_LIVE_TRAFFIC",
			"DISTANCES_ARE_OF_FASTEST_ROUTES");

	private ProposalBuilder() {
	}

	static Proposal build(OptimizationSnapshot snapshot, OptimizationProblem problem, OptimizationResult result,
			Geometry geometry, Timings timings, Map<String, Object> matrixInfo, List<String> extraNotes) {
		List<UUID> future = result.sequence() == null ? List.of() : result.sequence().stream().map(UUID::fromString).toList();
		List<UUID> completed = snapshot.completedInOrder();
		List<UUID> full = new ArrayList<>(completed);
		full.addAll(future);

		OptimizationResult.Candidate currentCandidate = result.candidates().get(0); // ORIGINAL_ORDER = ordem atual
		Metrics metrics = metrics(result.evaluation());
		Metrics current = metrics(currentCandidate.evaluation());

		List<Baseline> baselines = result.candidates().stream()
			.map(c -> new Baseline(c.strategy(), c.evaluation() == null ? null : metrics(c.evaluation()), c.score(),
					c.solveMillis(), c.solverStatus()))
			.toList();

		List<Violation> violations = result.evaluation().violations().stream()
			.map(v -> new Violation(v.type().name(), v.type().kind().name(), stopId(v.visitId())))
			.toList();
		List<Conflict> conflicts = snapshot.future().conflicts().stream()
			.map(c -> new Conflict(UUID.fromString(c.visitId()), c.type().name(), c.requiresDecision()))
			.toList();

		Savings savings = null;
		if (current.feasible() && metrics.feasible()) {
			savings = new Savings(current.distanceM() - metrics.distanceM(), pct(current.distanceM(), metrics.distanceM()),
					current.durationS() - metrics.durationS(), pct(current.durationS(), metrics.durationS()));
		}
		List<String> currentOrder = problem.currentSequence();
		List<Move> moves = new ArrayList<>();
		for (int i = 0; i < future.size(); i++) {
			int from = currentOrder.indexOf(future.get(i).toString());
			if (from != i) {
				moves.add(new Move(future.get(i), completed.size() + from + 1, completed.size() + i + 1));
			}
		}
		int locked = (int) problem.visits().stream().filter(v -> v.lockedPosition() != null).count();
		int hardWindows = (int) problem.visits().stream().filter(v -> v.hasWindow() && v.windowHard()).count();
		int hardMissed = (int) result.evaluation().violations().stream()
			.filter(v -> v.type() == RouteEvaluation.Violation.Type.TIME_WINDOW_MISSED)
			.count();
		int preferredLate = (int) result.evaluation().violations().stream()
			.filter(v -> v.type() == RouteEvaluation.Violation.Type.PREFERRED_WINDOW_MISSED)
			.count();
		List<UUID> needsReview = future.stream().filter(id -> !snapshot.buildingPrecision().getOrDefault(id, false))
			.toList();

		List<String> notes = new ArrayList<>(extraNotes);
		switch (result.quality()) {
			case FEASIBLE_APPROXIMATE -> notes.add("APPROXIMATE_SOLUTION_NOT_PROVEN_OPTIMAL");
			case INFEASIBLE -> notes.add("INFEASIBLE_CANNOT_APPLY");
			case OPTIMAL -> notes.add("PROVEN_OPTIMAL");
		}
		if (!"OR_TOOLS".equals(result.chosenStrategy())) {
			notes.add("BASELINE_KEPT_SOLVER_NOT_BETTER");
		}
		if (conflicts.stream().anyMatch(c -> !c.requiresDecision())) {
			notes.add("USER_APPROVED_RELAXATIONS_APPLIED");
		}
		if (!needsReview.isEmpty()) {
			notes.add("SOME_LOCATIONS_ARE_APPROXIMATE");
		}
		Explanation explanation = new Explanation(savings, result.gainOverOriginalPct(), moves.size(), moves, locked,
				completed.size(), hardWindows - hardMissed, hardWindows, preferredLate, needsReview, notes, DISCLAIMERS);
		return new Proposal(result.quality().name(), result.objective().name(), result.chosenStrategy(), full, future,
				completed, metrics, current, baselines, violations, conflicts, explanation, geometry, timings, matrixInfo);
	}

	static Metrics metrics(RouteEvaluation e) {
		return new Metrics(e.distanceM(), e.totalDurationS(), e.travelS(), e.serviceS(), e.waitS(), e.lateS(),
				e.feasible(), e.hardViolations().size(), e.softViolations().size());
	}

	private static UUID stopId(String visitId) {
		try {
			return UUID.fromString(visitId);
		}
		catch (RuntimeException e) {
			return null; // "END": trecho até o destino
		}
	}

	private static Double pct(long reference, long value) {
		return reference == 0 ? null : Math.round(1000.0 * (reference - value) / reference) / 10.0;
	}

	/** Visitas da rota futura, por id (para contagens). */
	static Map<String, Visit> visitsById(OptimizationProblem p) {
		return p.visitById();
	}

}
