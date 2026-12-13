package br.dev.deliveryintelligence.optimization;

import java.util.List;

/**
 * Resultado do validador para uma sequência. Totais calculados só pela matriz (independe da estratégia).
 *
 * @param totalDurationS deslocamento + espera por janela + atendimento
 */
public record RouteEvaluation(boolean feasible, List<Violation> violations, long distanceM, long travelS, long waitS,
		long serviceS, long totalDurationS, List<Leg> legs) {

	/** Trecho entre dois nós da matriz, com chegada no destino (segundos desde a partida). */
	public record Leg(int from, int to, long distanceM, long durationS, long arrivalS) {
	}

	public record Violation(Type type, String visitId) {

		public enum Type {

			MISSING_VISIT, DUPLICATE_VISIT, UNKNOWN_VISIT, UNREACHABLE_LEG, LOCK_VIOLATED, SETTLED_MOVED,
			TIME_WINDOW_MISSED

		}
	}

}
