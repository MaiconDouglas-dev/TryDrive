package br.dev.deliveryintelligence.optimization;

/** Qualidade declarada de uma solução. Nunca {@link #OPTIMAL} sem prova do solver (ADR-0005). */
public enum SolutionQuality {

	/** O OR-Tools provou otimalidade ({@code ROUTING_OPTIMAL}) e o validador não achou violação alguma. */
	OPTIMAL,
	/** Sem violação obrigatória, mas sem prova de ótimo (heurística, limite de tempo ou baseline). */
	FEASIBLE_APPROXIMATE,
	/** Nenhuma sequência encontrada respeita todas as restrições obrigatórias. */
	INFEASIBLE

}
