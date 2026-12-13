package br.dev.deliveryintelligence.optimization;

/**
 * Uma parada a visitar. Horários em segundos desde a partida da rota.
 *
 * @param lockedPosition posição 1..n obrigatória, ou null
 * @param settled já visitada: mantém a posição atual
 */
public record Visit(String id, int serviceTimeS, Integer windowStartS, Integer windowEndS, Integer lockedPosition,
		boolean settled) {

	public Visit {
		if (id == null || id.isBlank()) {
			throw new IllegalArgumentException("id obrigatório");
		}
		if (serviceTimeS < 0) {
			throw new IllegalArgumentException("serviceTimeS negativo");
		}
		if ((windowStartS == null) != (windowEndS == null) || (windowStartS != null && windowStartS > windowEndS)) {
			throw new IllegalArgumentException("Janela inválida");
		}
	}

	public static Visit simple(String id) {
		return new Visit(id, 0, null, null, null, false);
	}

}
