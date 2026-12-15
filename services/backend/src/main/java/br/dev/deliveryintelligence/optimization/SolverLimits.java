package br.dev.deliveryintelligence.optimization;

import java.time.Duration;

/**
 * Limites do otimizador.
 *
 * @param horizonS maior instante (segundos desde a partida) admitido para qualquer atendimento
 * @param softWindowPenaltyPerSecond custo de cada segundo de atraso numa janela de PREFERÊNCIA, nas unidades do
 * objetivo (segundos para duração, metros para distância). Mesmo peso no OR-Tools e na escolha final.
 */
public record SolverLimits(Duration upTo20, Duration upTo50, Duration upTo100, Duration above100, long horizonS,
		long softWindowPenaltyPerSecond) {

	/** Proposta do OPTIMIZATION_PLAN.md: 2 s até 20 paradas, 5 s até 50, 10 s até 100, 20 s acima. */
	public static SolverLimits defaults() {
		return new SolverLimits(Duration.ofSeconds(2), Duration.ofSeconds(5), Duration.ofSeconds(10),
				Duration.ofSeconds(20), 48 * 3600, 10);
	}

	public Duration timeFor(int stops) {
		if (stops <= 20) {
			return upTo20;
		}
		if (stops <= 50) {
			return upTo50;
		}
		return stops <= 100 ? upTo100 : above100;
	}

}
