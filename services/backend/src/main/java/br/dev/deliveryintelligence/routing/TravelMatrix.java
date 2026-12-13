package br.dev.deliveryintelligence.routing;

/**
 * Matriz viária assimétrica entre pontos: {@code [i][j]} = de i para j. {@link #UNREACHABLE} quando o motor não acha
 * caminho — nunca é preenchido com estimativa em linha reta.
 *
 * @param provider quem calculou (ex.: "osrm")
 * @param freeFlow durações sem trânsito real (OSRM): precisam ser rotuladas como estimativa na interface
 * @param snapDistanceMeters quanto cada ponto foi deslocado até a via mais próxima (null se o provedor não informa).
 * Valor alto indica coordenada válida mas fora de via (mar, mata, pino errado).
 */
public record TravelMatrix(long[][] distanceMeters, long[][] durationSeconds, String provider, boolean freeFlow,
		long[] snapDistanceMeters) {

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
		if (snapDistanceMeters != null && snapDistanceMeters.length != n) {
			throw new IllegalArgumentException("Distâncias de encaixe com tamanho diferente da matriz");
		}
	}

	public TravelMatrix(long[][] distanceMeters, long[][] durationSeconds, String provider, boolean freeFlow) {
		this(distanceMeters, durationSeconds, provider, freeFlow, null);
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

	/** Índices dos pontos encaixados longe demais da via informada. */
	public java.util.List<Integer> poorlySnapped(long maxMeters) {
		if (snapDistanceMeters == null) {
			return java.util.List.of();
		}
		return java.util.stream.IntStream.range(0, snapDistanceMeters.length)
			.filter(i -> snapDistanceMeters[i] > maxMeters).boxed().toList();
	}

}
