package br.dev.deliveryintelligence.optimization;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

import br.dev.deliveryintelligence.routing.TravelMatrix;

/**
 * Preparação da reotimização (OPTIMIZATION_PLAN.md §6; CTO REVIEW 003 item 12 e REVIEW 004 Missão 2).
 *
 * <ul>
 * <li><b>Histórico real</b> ({@link #completed()}): visitas concluídas na ordem em que foram feitas de verdade (pode
 * diferir da ordem planejada). Saem do problema e dos totais futuros.</li>
 * <li><b>Origem nova</b> = posição atual do entregador (nó 0 da matriz futura).</li>
 * <li><b>Fim</b>: {@code RETURN_TO_START} continua terminando na partida ORIGINAL da rota — no problema futuro isso é
 * um destino fixo ({@link EndPoint#ORIGINAL_START}); {@code FIXED_END} mantém o destino fixo; {@code OPEN} não tem
 * fim.</li>
 * <li><b>Relógio</b> recomeça em zero "agora": janelas deslocadas pelo tempo decorrido.</li>
 * <li><b>Nada obrigatório é relaxado sozinho.</b> Janela obrigatória vencida ou trava impossível viram conflito com
 * {@code requiresDecision}; enquanto houver um sem aprovação explícita, {@link #problem} recusa montar o problema.</li>
 * </ul>
 *
 * <p>Matriz a pedir, nesta ordem: {@link #matrixPoints()} = [posição atual, visitas futuras na ordem atual, fim].
 *
 * @param completed histórico real (ordem de execução)
 * @param remaining visitas futuras, janelas deslocadas e travas reindexadas
 * @param remainingOrder ordem atual das futuras (referência para "ordem original" e para pedir a matriz)
 * @param endMode modo de fim da rota original
 * @param endPoint qual ponto fecha o problema futuro
 * @param conflicts conflitos (informativos e que exigem decisão)
 */
public record FutureRoute(List<String> completed, List<Visit> remaining, List<String> remainingOrder, EndMode endMode,
		EndPoint endPoint, List<ConstraintConflict> conflicts) {

	/** Ponto que fecha a rota futura. */
	public enum EndPoint {

		/** Partida original da rota (rota com retorno). */
		ORIGINAL_START,
		/** Destino fixo da rota. */
		FIXED_END,
		/** Sem destino: termina na última parada. */
		NONE

	}

	/** Papel de cada ponto da matriz futura, na ordem em que a matriz deve ser pedida. */
	public sealed interface Point permits CurrentPosition, VisitPoint, EndPointRef {
	}

	public record CurrentPosition() implements Point {
	}

	public record VisitPoint(String visitId) implements Point {
	}

	public record EndPointRef(EndPoint endPoint) implements Point {
	}

	/**
	 * Aprovação explícita de flexibilizar UMA restrição de UMA parada (CTO REVIEW 005: vinculada à restrição, não só à
	 * parada; a versão da rota é conferida por quem chama).
	 */
	public record Approval(String visitId, ConstraintConflict.Type type) {
	}

	/** Sem relaxamentos aprovados. */
	public static FutureRoute plan(List<Visit> visits, List<String> executedHistory, List<String> currentSequence,
			EndMode endMode, long elapsedS) {
		return plan(visits, executedHistory, currentSequence, endMode, elapsedS, Set.of());
	}

	/**
	 * @param visits todas as visitas da rota (as concluídas com {@code settled = true})
	 * @param executedHistory visitas concluídas na ordem REAL de execução (deve conter exatamente as {@code settled})
	 * @param currentSequence ordem planejada atual, completa
	 * @param elapsedS segundos desde a partida da rota até agora
	 * @param approvals restrições (parada + tipo) que o usuário aprovou flexibilizar explicitamente
	 */
	public static FutureRoute plan(List<Visit> visits, List<String> executedHistory, List<String> currentSequence,
			EndMode endMode, long elapsedS, Set<Approval> approvals) {
		Map<String, Visit> byId = new HashMap<>();
		visits.forEach(v -> byId.put(v.id(), v));
		Set<String> settled = new HashSet<>();
		visits.stream().filter(Visit::settled).forEach(v -> settled.add(v.id()));
		if (executedHistory.size() != settled.size() || !settled.equals(new HashSet<>(executedHistory))) {
			throw new IllegalArgumentException("Histórico de execução deve conter exatamente as visitas concluídas");
		}
		if (currentSequence.size() != visits.size() || !byId.keySet().equals(new HashSet<>(currentSequence))) {
			throw new IllegalArgumentException("Sequência atual deve conter todas as visitas");
		}

		List<ConstraintConflict> conflicts = new ArrayList<>();
		for (String id : executedHistory) {
			if (byId.get(id).lockedPosition() != null) {
				conflicts.add(new ConstraintConflict(ConstraintConflict.Type.LOCK_ON_SETTLED_VISIT, id));
			}
		}
		int done = executedHistory.size(); // as posições 1..done da rota já foram ocupadas pelo histórico real
		int futureCount = visits.size() - done;
		List<Visit> remaining = new ArrayList<>();
		List<String> order = new ArrayList<>();
		for (String id : currentSequence) {
			Visit v = byId.get(id);
			if (v.settled()) {
				continue;
			}
			Integer lock = null;
			if (v.lockedPosition() != null) {
				int reindexed = v.lockedPosition() - done;
				if (v.lockedPosition() <= done) {
					conflicts.add(conflict(ConstraintConflict.Type.LOCK_ON_SETTLED_POSITION, id, approvals));
				}
				else if (reindexed > futureCount) {
					conflicts.add(conflict(ConstraintConflict.Type.LOCK_OUT_OF_RANGE, id, approvals));
				}
				else {
					lock = reindexed;
				}
			}
			Integer start = v.windowStartS();
			Integer end = v.windowEndS();
			boolean hard = v.windowHard();
			if (v.hasWindow()) {
				long shiftedEnd = end - elapsedS;
				if (shiftedEnd < 0) {
					if (hard) {
						boolean approved = approvals.contains(new Approval(id, ConstraintConflict.Type.WINDOW_ALREADY_CLOSED));
						conflicts.add(conflict(ConstraintConflict.Type.WINDOW_ALREADY_CLOSED, id, approvals));
						if (approved) {
							hard = false; // decisão explícita: segue como preferência atrasada
						}
						// sem aprovação, a restrição obrigatória fica como está e o problema não é montado
					}
					else {
						conflicts.add(new ConstraintConflict(ConstraintConflict.Type.PREFERRED_WINDOW_ALREADY_CLOSED, id));
					}
					start = 0;
					end = 0;
				}
				else {
					start = (int) Math.max(0, start - elapsedS);
					end = (int) shiftedEnd;
				}
			}
			remaining.add(new Visit(id, v.serviceTimeS(), start, end, lock, false, hard));
			order.add(id);
		}
		EndPoint endPoint = switch (endMode) {
			case RETURN_TO_START -> EndPoint.ORIGINAL_START;
			case FIXED_END -> EndPoint.FIXED_END;
			case OPEN -> EndPoint.NONE;
		};
		return new FutureRoute(List.copyOf(executedHistory), List.copyOf(remaining), List.copyOf(order), endMode,
				endPoint, List.copyOf(conflicts));
	}

	/** Conflito que relaxaria restrição obrigatória: deixa de exigir decisão só com aprovação DESTA restrição. */
	private static ConstraintConflict conflict(ConstraintConflict.Type type, String id, Set<Approval> approvals) {
		return new ConstraintConflict(type, id, !approvals.contains(new Approval(id, type)));
	}

	/** Modo de fim do problema futuro: com retorno, o fim é a partida original, que vira destino fixo. */
	public EndMode problemEndMode() {
		return endPoint == EndPoint.NONE ? EndMode.OPEN : EndMode.FIXED_END;
	}

	/** Ordem dos pontos para pedir a matriz futura. */
	public List<Point> matrixPoints() {
		List<Point> points = new ArrayList<>();
		points.add(new CurrentPosition());
		remainingOrder.forEach(id -> points.add(new VisitPoint(id)));
		if (endPoint != EndPoint.NONE) {
			points.add(new EndPointRef(endPoint));
		}
		return List.copyOf(points);
	}

	/** Conflitos que ainda bloqueiam a otimização. */
	public List<ConstraintConflict> pendingDecisions() {
		return conflicts.stream().filter(ConstraintConflict::requiresDecision).toList();
	}

	/**
	 * Monta o problema futuro com a matriz pedida na ordem de {@link #matrixPoints()} e acrescenta os conflitos que
	 * dependem da matriz.
	 *
	 * @throws IllegalStateException se há conflito que exige decisão ainda não aprovada
	 */
	public Prepared problem(TravelMatrix matrix) {
		List<ConstraintConflict> pending = pendingDecisions();
		if (!pending.isEmpty()) {
			throw new IllegalStateException("Decisão do usuário pendente para " + pending.size() + " conflito(s)");
		}
		OptimizationProblem problem = new OptimizationProblem(matrix, remaining, problemEndMode(), remainingOrder);
		List<ConstraintConflict> all = new ArrayList<>(conflicts);
		all.addAll(ConflictDetector.check(problem));
		return new Prepared(problem, List.copyOf(all));
	}

	public record Prepared(OptimizationProblem problem, List<ConstraintConflict> conflicts) {
	}

}
