package br.dev.deliveryintelligence.optimization;

/** Conflito entre restrições detectado ANTES de otimizar — informado, nunca descartado em silêncio. */
public record ConstraintConflict(Type type, String visitId) {

	public enum Type {

		/** Trava apontava para uma posição já ocupada por parada visitada: a trava foi desconsiderada. */
		LOCK_ON_SETTLED_POSITION,
		/** Parada já visitada tinha trava: é histórico, a trava não se aplica mais. */
		LOCK_ON_SETTLED_VISIT,
		/** Depois de reindexar, a trava cai fora da rota futura. */
		LOCK_OUT_OF_RANGE,
		/** A janela já terminou: a parada segue na rota como preferência atrasada. */
		WINDOW_ALREADY_CLOSED,
		/** Nem indo direto da origem dá para chegar antes do fim da janela obrigatória. */
		HARD_WINDOW_UNREACHABLE_IN_TIME,
		/** Travada em 1º, mas a ida direta da origem chega depois do fim da janela obrigatória. */
		LOCK_AND_WINDOW_INCOMPATIBLE,
		/** Nenhum trecho da matriz chega a esta parada. */
		UNREACHABLE_VISIT

	}

}
