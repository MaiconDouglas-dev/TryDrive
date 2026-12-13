package br.dev.deliveryintelligence.routing;

/**
 * Matriz viária assimétrica entre pontos: {@code [i][j]} = de i para j. {@link #UNREACHABLE} quando o motor não acha
 * caminho — nunca é preenchido com estimativa em linha reta.
 *
 * @param provider quem calculou (ex.: "osrm")
 * @param freeFlow durações sem trânsito real (OSRM): precisam ser rotuladas como estimativa na interface
 */
public record TravelMatrix(long[][] distanceMeters, long[][] durationSeconds, String provider, boolean freeFlow) {

	public static final long UNREACHABLE = -1;

	public TravelMatrix {
		int n = distanceMeters.length;
		if (n == 0 || durationSeconds.length != n) {
			throw new IllegalArgumentException("Matriz vazia ou com dimensões diferentes");
		}
		for (int i = 0; i < n; i++) {
			if (distanceMeters[i].length != n || durationSeconds[i].length != n) {
				throw new IllegalArgumentException("Matriz não quadrada");
			}
		}
	}

	public int size() {
		return distanceMeters.length;
	}

	public boolean reachable(int from, int to) {
		return distanceMeters[from][to] != UNREACHABLE && durationSeconds[from][to] != UNREACHABLE;
	}

	public long distance(int from, int to) {
		return distanceMeters[from][to];
	}

	public long duration(int from, int to) {
		return durationSeconds[from][to];
	}

}
