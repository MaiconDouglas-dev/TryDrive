package br.dev.deliveryintelligence.optimization;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;

/**
 * Preparação da reotimização (CTO REVIEW 003, item 12; OPTIMIZATION_PLAN.md §6). Separa o histórico (paradas já
 * visitadas, que saem do problema e dos totais futuros) da rota futura, cuja origem passa a ser a posição atual do
 * entregador. O relógio da rota futura começa em zero "agora": janelas são deslocadas pelo tempo já decorrido.
 *
 * <p>Uso: {@code plan()} devolve a ordem dos pontos para pedir a nova matriz — [posição atual, visitas futuras na ordem
 * atual, fim fixo se houver] — e, com a matriz em mãos, {@code problem(matrix)} monta o problema a otimizar.
 *
 * @param completed visitas já concluídas, na ordem em que estavam (histórico; não entram na matriz)
 * @param remaining visitas futuras, com janelas deslocadas e travas reindexadas
 */
public record FutureRoute(List<String> completed, List<Visit> remaining, List<String> remainingOrder,
		EndMode endMode, List<ConstraintConflict> conflicts) {

	/**
	 * @param visits todas as visitas da rota (as concluídas com {@code settled = true})
	 * @param currentSequence ordem atual completa
	 * @param elapsedS segundos desde a partida da rota até agora
	 */
	public static FutureRoute plan(List<Visit> visits, List<String> currentSequence, EndMode endMode, long elapsedS) {
		Map<String, Visit> byId = new java.util.HashMap<>();
		visits.forEach(v -> byId.put(v.id(), v));
		List<ConstraintConflict> conflicts = new ArrayList<>();
		List<String> completed = new ArrayList<>();
		boolean[] settledAt = new boolean[currentSequence.size() + 2];
		for (int pos = 1; pos <= currentSequence.size(); pos++) {
			Visit v = byId.get(currentSequence.get(pos - 1));
			if (v.settled()) {
				completed.add(v.id());
				settledAt[pos] = true;
				if (v.lockedPosition() != null) {
					conflicts.add(new ConstraintConflict(ConstraintConflict.Type.LOCK_ON_SETTLED_VISIT, v.id()));
				}
			}
		}
		int futureCount = currentSequence.size() - completed.size();
		List<Visit> remaining = new ArrayList<>();
		List<String> order = new ArrayList<>();
		for (String id : currentSequence) {
			Visit v = byId.get(id);
			if (v.settled()) {
				continue;
			}
			Integer lock = null;
			if (v.lockedPosition() != null) {
				int p = v.lockedPosition();
				if (p < settledAt.length && settledAt[p]) {
					conflicts.add(new ConstraintConflict(ConstraintConflict.Type.LOCK_ON_SETTLED_POSITION, id));
				}
				else {
					int settledBefore = 0;
					for (int q = 1; q < Math.min(p, settledAt.length); q++) {
						settledBefore += settledAt[q] ? 1 : 0;
					}
					int reindexed = p - settledBefore;
					if (reindexed < 1 || reindexed > futureCount) {
						conflicts.add(new ConstraintConflict(ConstraintConflict.Type.LOCK_OUT_OF_RANGE, id));
					}
					else {
						lock = reindexed;
					}
				}
			}
			Integer start = v.windowStartS();
			Integer end = v.windowEndS();
			boolean hard = v.windowHard();
			if (v.hasWindow()) {
				long shiftedEnd = end - elapsedS;
				if (shiftedEnd < 0) {
					conflicts.add(new ConstraintConflict(ConstraintConflict.Type.WINDOW_ALREADY_CLOSED, id));
					start = 0;
					end = 0;
					hard = false; // segue na rota; o atraso aparece como violação de preferência
				}
				else {
					start = (int) Math.max(0, start - elapsedS);
					end = (int) shiftedEnd;
				}
			}
			remaining.add(new Visit(id, v.serviceTimeS(), start, end, lock, false, hard));
			order.add(id);
		}
		return new FutureRoute(List.copyOf(completed), List.copyOf(remaining), List.copyOf(order), endMode,
				List.copyOf(conflicts));
	}

	/**
	 * Monta o problema futuro com a matriz já pedida na ordem [posição atual, {@link #remainingOrder()}, fim fixo] e
	 * acrescenta os conflitos que dependem da matriz.
	 */
	public Prepared problem(br.dev.deliveryintelligence.routing.TravelMatrix matrix) {
		OptimizationProblem problem = new OptimizationProblem(matrix, remaining, endMode, remainingOrder);
		List<ConstraintConflict> all = new ArrayList<>(conflicts);
		all.addAll(ConflictDetector.check(problem));
		return new Prepared(problem, List.copyOf(all));
	}

	public record Prepared(OptimizationProblem problem, List<ConstraintConflict> conflicts) {
	}

}
