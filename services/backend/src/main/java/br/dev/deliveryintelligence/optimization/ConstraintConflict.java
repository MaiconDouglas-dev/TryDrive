package br.dev.deliveryintelligence.optimization;

/**
 * Conflito entre restrições detectado ANTES de otimizar — informado, nunca descartado em silêncio.
 *
 * @param requiresDecision {@code true} quando resolver o conflito exige RELAXAR uma restrição obrigatória: a otimização
 * fica bloqueada até o usuário decidir explicitamente (CTO REVIEW 004, Missão 2). {@code false} = só informativo.
 */
public record ConstraintConflict(Type type, String visitId, boolean requiresDecision) {

	public ConstraintConflict(Type type, String visitId) {
		this(type, visitId, type.requiresDecision);
	}

	public enum Type {

		/** Trava aponta para uma posição já ocupada pelo histórico real: só vale com decisão (vira sem trava). */
		LOCK_ON_SETTLED_POSITION(true),
		/** Parada já visitada tinha trava: é histórico, a trava não se aplica mais (informativo). */
		LOCK_ON_SETTLED_VISIT(false),
		/** Depois de reindexar, a trava cai fora da rota futura: só vale com decisão (vira sem trava). */
		LOCK_OUT_OF_RANGE(true),
		/** Janela OBRIGATÓRIA já terminou: só segue na rota com decisão (vira preferência atrasada). */
		WINDOW_ALREADY_CLOSED(true),
		/** Janela de PREFERÊNCIA já terminou: segue como atraso, sem decisão (informativo). */
		PREFERRED_WINDOW_ALREADY_CLOSED(false),
		/** Nem indo direto da origem dá para chegar antes do fim da janela obrigatória (a rota sairá inviável). */
		HARD_WINDOW_UNREACHABLE_IN_TIME(false),
		/** Travada em 1º, mas a ida direta da origem chega depois do fim da janela obrigatória. */
		LOCK_AND_WINDOW_INCOMPATIBLE(false),
		/** Nenhum trecho da matriz chega a esta parada. */
		UNREACHABLE_VISIT(false);

		private final boolean requiresDecision;

		Type(boolean requiresDecision) {
			this.requiresDecision = requiresDecision;
		}

		/** Resolver exige relaxar uma restrição obrigatória (só com aprovação explícita). */
		public boolean requiresDecision() {
			return requiresDecision;
		}

	}

}
