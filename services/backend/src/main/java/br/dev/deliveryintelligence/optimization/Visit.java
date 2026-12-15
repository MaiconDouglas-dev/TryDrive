package br.dev.deliveryintelligence.optimization;

/**
 * Uma parada a visitar. Horários em segundos desde a partida da rota.
 *
 * @param lockedPosition posição 1..n obrigatória, ou null
 * @param settled já visitada: mantém a posição atual
 * @param windowHard janela obrigatória (perder = rota inviável) ou preferência (perder = atraso penalizado)
 */
public record Visit(String id, int serviceTimeS, Integer windowStartS, Integer windowEndS, Integer lockedPosition,
		boolean settled, boolean windowHard) {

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

	/** Janela obrigatória (compatível com o ciclo 2.1). */
	public Visit(String id, int serviceTimeS, Integer windowStartS, Integer windowEndS, Integer lockedPosition,
			boolean settled) {
		this(id, serviceTimeS, windowStartS, windowEndS, lockedPosition, settled, true);
	}

	public static Visit simple(String id) {
		return new Visit(id, 0, null, null, null, false);
	}

	public boolean hasWindow() {
		return windowStartS != null;
	}

}
