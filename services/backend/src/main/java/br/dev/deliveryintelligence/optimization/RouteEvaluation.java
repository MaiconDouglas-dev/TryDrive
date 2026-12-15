package br.dev.deliveryintelligence.optimization;

import java.util.List;

/**
 * Resultado do validador para uma sequência. Totais calculados só pela matriz (independe da estratégia).
 *
 * @param feasible nenhuma violação de restrição OBRIGATÓRIA (preferências não tornam a rota inviável)
 * @param totalDurationS deslocamento + espera por janela + atendimento
 * @param lateS soma dos atrasos em janelas de preferência (segundos depois do fim da janela)
 */
public record RouteEvaluation(boolean feasible, List<Violation> violations, long distanceM, long travelS, long waitS,
		long serviceS, long totalDurationS, long lateS, List<Leg> legs) {

	/** Trecho entre dois nós da matriz, com chegada no destino (segundos desde a partida). */
	public record Leg(int from, int to, long distanceM, long durationS, long arrivalS) {
	}

	public record Violation(Type type, String visitId) {

		/** Obrigatória (torna a rota inviável) ou preferência (penaliza, não invalida). */
		public enum Kind {

			HARD, SOFT

		}

		public enum Type {

			MISSING_VISIT(Kind.HARD), DUPLICATE_VISIT(Kind.HARD), UNKNOWN_VISIT(Kind.HARD), UNREACHABLE_LEG(Kind.HARD),
			LOCK_VIOLATED(Kind.HARD), SETTLED_MOVED(Kind.HARD), TIME_WINDOW_MISSED(Kind.HARD),
			/** Chegou depois do fim de uma janela de PREFERÊNCIA. */
			PREFERRED_WINDOW_MISSED(Kind.SOFT);

			private final Kind kind;

			Type(Kind kind) {
				this.kind = kind;
			}

			public Kind kind() {
				return kind;
			}

		}

		public Kind kind() {
			return type.kind();
		}
	}

	public List<Violation> hardViolations() {
		return violations.stream().filter(v -> v.kind() == Violation.Kind.HARD).toList();
	}

	public List<Violation> softViolations() {
		return violations.stream().filter(v -> v.kind() == Violation.Kind.SOFT).toList();
	}

	/** Custo pelo objetivo, só da parte que o objetivo mede (sem penalidades). */
	public long objectiveValue(Objective objective) {
		return objective == Objective.DISTANCE ? distanceM : totalDurationS;
	}

}
