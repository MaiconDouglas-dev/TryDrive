package br.dev.deliveryintelligence.routes.planning;

import java.time.Instant;
import java.time.LocalTime;
import java.util.List;
import java.util.Map;
import java.util.UUID;

/** Tipos trocados entre API, fila e worker de otimização (JSON gravado em {@code optimization_run}). */
public final class OptimizationModel {

	private OptimizationModel() {
	}

	public enum Kind {

		/** Rota ainda não iniciada: otimiza todas as paradas a partir da partida. */
		OPTIMIZE,
		/** Durante o expediente: otimiza só as pendentes a partir da posição atual, preservando o histórico real. */
		REOPTIMIZE

	}

	public enum Status {

		QUEUED, RUNNING, SUCCEEDED, FAILED, CANCELLED, STALE;

		public boolean active() {
			return this == QUEUED || this == RUNNING;
		}
	}

	public record Point(double lat, double lng) {

		@Override
		public String toString() {
			return "Point[***]";
		}
	}

	/** Aprovação de flexibilizar UMA restrição de UMA parada, vinculada à revisão da rota que o usuário viu. */
	public record Approval(UUID stopId, String constraint, long routeRevision) {
	}

	/** Pedido como foi aceito (gravado; o worker usa exatamente isto). */
	public record StoredRequest(Kind kind, String objective, LocalTime departureTime, Point currentPosition,
			List<Approval> approvals, long routeRevision) {
	}

	/** Conflito que exige decisão (409 {@code CONSTRAINT_DECISION_REQUIRED}). */
	public record Conflict(UUID stopId, String type, boolean requiresDecision) {
	}

	public record Metrics(long distanceM, long durationS, long travelS, long serviceS, long waitS, long lateS,
			boolean feasible, int hardViolations, int softViolations) {
	}

	public record Baseline(String strategy, Metrics metrics, long score, Long solveMillis, String solverStatus) {
	}

	public record Move(UUID stopId, int from, int to) {
	}

	public record Violation(String type, String kind, UUID stopId) {
	}

	/** Economia FÍSICA (km, tempo) contra a ordem atual — separada da melhoria de pontuação (que inclui penalidades). */
	public record Savings(Long distanceM, Double distancePct, Long durationS, Double durationPct) {
	}

	public record Timings(long queueMs, long snapshotMs, long matrixMs, long optimizeMs, long geometryMs,
			long totalMs) {
	}

	public record Geometry(String polyline6, long distanceM, long durationS) {

		@Override
		public String toString() {
			return "Geometry[" + distanceM + " m]";
		}
	}

	/**
	 * Explicação estruturada para o app (CTO REVIEW 005, Missão 9). Nada aqui é gerado por IA: tudo vem do validador.
	 * {@code disclaimers}: rótulos obrigatórios (ex.: durações sem trânsito real).
	 */
	public record Explanation(Savings physicalSavings, Double scoreImprovementPct, int stopsMoved, List<Move> moves,
			int lockedPreserved, int settledPreserved, int hardWindowsMet, int hardWindows, int preferredLate,
			List<UUID> locationsNeedingReview, List<String> notes, List<String> disclaimers) {
	}

	/** Proposta pronta para o usuário aplicar (ou não). {@code sequence}: ordem COMPLETA (histórico + futuro). */
	public record Proposal(String quality, String objective, String strategy, List<UUID> sequence,
			List<UUID> futureSequence, List<UUID> completedInOrder, Metrics metrics, Metrics current,
			List<Baseline> baselines, List<Violation> violations, List<Conflict> conflicts, Explanation explanation,
			Geometry geometry, Timings timings, Map<String, Object> matrix) {
	}

	/** Visão de uma execução na API. */
	public record RunView(UUID id, UUID routeId, Kind kind, String objective, Status status, long routeRevision,
			int attempts, Instant queuedAt, Instant startedAt, Instant finishedAt, String errorCode,
			Map<String, Object> errorDetails, Proposal proposal, UUID appliedVersionId, Instant appliedAt) {
	}

}
