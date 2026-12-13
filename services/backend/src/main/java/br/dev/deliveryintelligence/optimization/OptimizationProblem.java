package br.dev.deliveryintelligence.optimization;

import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.function.Function;
import java.util.stream.Collectors;

import br.dev.deliveryintelligence.routing.TravelMatrix;

/**
 * Problema de 1 veículo. Índices da matriz: 0 = partida, 1..n = visitas na ordem de {@code visits}, n+1 = fim fixo
 * (só com {@link EndMode#FIXED_END}).
 *
 * @param currentSequence ordem atual (ids), referência para paradas já visitadas e para a estratégia "ordem original"
 */
public record OptimizationProblem(TravelMatrix matrix, List<Visit> visits, EndMode endMode, List<String> currentSequence) {

	public OptimizationProblem {
		visits = List.copyOf(visits);
		currentSequence = List.copyOf(currentSequence);
		int expected = visits.size() + 1 + (endMode == EndMode.FIXED_END ? 1 : 0);
		if (matrix.size() != expected) {
			throw new IllegalArgumentException("Matriz " + matrix.size() + "x" + matrix.size() + ", esperado " + expected);
		}
		Set<String> ids = new HashSet<>();
		Set<Integer> locks = new HashSet<>();
		for (Visit v : visits) {
			if (!ids.add(v.id())) {
				throw new IllegalArgumentException("Visita repetida");
			}
			if (v.lockedPosition() != null
					&& (v.lockedPosition() < 1 || v.lockedPosition() > visits.size() || !locks.add(v.lockedPosition()))) {
				throw new IllegalArgumentException("Trava fora da faixa ou repetida");
			}
		}
		if (currentSequence.size() != visits.size() || !ids.equals(new HashSet<>(currentSequence))) {
			throw new IllegalArgumentException("Sequência atual deve conter todas as visitas");
		}
	}

	public int size() {
		return visits.size();
	}

	/** Índice da visita na matriz. */
	public int nodeOf(String visitId) {
		return indexById().get(visitId) + 1;
	}

	public int endNode() {
		return switch (endMode) {
			case RETURN_TO_START -> 0;
			case FIXED_END -> visits.size() + 1;
			case OPEN -> -1;
		};
	}

	public Map<String, Integer> indexById() {
		return java.util.stream.IntStream.range(0, visits.size()).boxed()
			.collect(Collectors.toMap(i -> visits.get(i).id(), Function.identity()));
	}

	public Map<String, Visit> visitById() {
		return visits.stream().collect(Collectors.toMap(Visit::id, Function.identity()));
	}

}
