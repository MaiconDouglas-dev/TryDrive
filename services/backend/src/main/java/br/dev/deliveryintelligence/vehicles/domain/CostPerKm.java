package br.dev.deliveryintelligence.vehicles.domain;

import java.math.BigDecimal;

/**
 * Custo estimado por km em centavos, com 2 casas (é uma taxa, não um valor cobrado: arredondar para centavo
 * inteiro erraria até 3% numa moto). {@code cents} é null quando não há dados para calcular.
 */
public record CostPerKm(BigDecimal cents, Source source) {

	public enum Source {

		/** Informado pelo usuário; pode incluir manutenção, depreciação etc. */
		OVERRIDE,
		/** Preço da energia ÷ consumo. Só combustível. */
		FUEL_ONLY,
		/** Faltam consumo ou preço. */
		UNKNOWN

	}

}
