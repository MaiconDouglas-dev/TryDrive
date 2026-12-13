package br.dev.deliveryintelligence.optimization;

import java.util.Random;

import br.dev.deliveryintelligence.routing.TravelMatrix;

/**
 * Matrizes SINTÉTICAS para testar algoritmos (não são distâncias reais): pontos aleatórios numa grade de ~10 km,
 * distância "de quarteirão" (Manhattan) × 1,0–1,4 de desvio, assimétrica (mão única), velocidade 20–40 km/h.
 */
public final class SyntheticMatrix {

	private SyntheticMatrix() {
	}

	public static TravelMatrix random(int nodes, long seed) {
		Random random = new Random(seed);
		int[][] xy = new int[nodes][2];
		for (int i = 0; i < nodes; i++) {
			xy[i][0] = random.nextInt(10_000);
			xy[i][1] = random.nextInt(10_000);
		}
		long[][] distance = new long[nodes][nodes];
		long[][] duration = new long[nodes][nodes];
		for (int i = 0; i < nodes; i++) {
			for (int j = 0; j < nodes; j++) {
				if (i == j) {
					continue;
				}
				long manhattan = Math.abs(xy[i][0] - xy[j][0]) + Math.abs(xy[i][1] - xy[j][1]);
				distance[i][j] = Math.round(manhattan * (1.0 + random.nextDouble() * 0.4));
				double speedMs = (20 + random.nextInt(21)) / 3.6;
				duration[i][j] = Math.round(distance[i][j] / speedMs);
			}
		}
		return new TravelMatrix(distance, duration, "synthetic", true);
	}

	/** Matriz à mão (mesma para distância e duração). */
	public static TravelMatrix of(long[][] values) {
		long[][] copy = new long[values.length][];
		for (int i = 0; i < values.length; i++) {
			copy[i] = values[i].clone();
		}
		return new TravelMatrix(values, copy, "hand", true);
	}

}
