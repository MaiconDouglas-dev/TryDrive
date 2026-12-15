package br.dev.deliveryintelligence.routes.planning;

import java.time.Duration;
import java.time.LocalTime;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;

import br.dev.deliveryintelligence.optimization.ConstraintConflict;
import br.dev.deliveryintelligence.optimization.EndMode;
import br.dev.deliveryintelligence.optimization.FutureRoute;
import br.dev.deliveryintelligence.optimization.Visit;
import br.dev.deliveryintelligence.platform.ConflictException;
import br.dev.deliveryintelligence.routes.domain.GeoPoint;
import br.dev.deliveryintelligence.routes.domain.Route;
import br.dev.deliveryintelligence.routes.domain.Stop;
import br.dev.deliveryintelligence.routing.Coordinate;
import br.dev.deliveryintelligence.routes.planning.OptimizationModel.Kind;
import br.dev.deliveryintelligence.routes.planning.OptimizationModel.StoredRequest;

/**
 * Fotografia imutável da rota para uma otimização: visitas (janelas relativas à partida), plano futuro
 * ({@link FutureRoute}) e os pontos da matriz NA ORDEM do plano. Montada numa transação curta; o worker usa fora dela.
 *
 * <p>Janelas das paradas são OBRIGATÓRIAS neste ciclo (a parada ainda não distingue preferência). Partida: agora
 * (reotimização) ou o horário pedido / 08:00 (rota de outro dia).
 */
record OptimizationSnapshot(UUID routeId, long routeRevision, Kind kind, FutureRoute future, List<Coordinate> points,
		List<UUID> completedInOrder, Map<UUID, Boolean> buildingPrecision) {

	static final String ROUTE_START_REQUIRED = "ROUTE_START_REQUIRED";

	static final String CURRENT_POSITION_REQUIRED = "CURRENT_POSITION_REQUIRED";

	static final String STOPS_WITHOUT_LOCATION = "STOPS_WITHOUT_LOCATION";

	static final String ROUTE_IN_PROGRESS = "ROUTE_IN_PROGRESS";

	static final String NO_STOPS = "NO_STOPS";

	static final String CONSTRAINT_DECISION_REQUIRED = "CONSTRAINT_DECISION_REQUIRED";

	/**
	 * @param sequence ordem atual (versão corrente)
	 * @param completionOrder paradas com evento, na ordem real do último evento
	 * @param departure partida em hora local do dia de serviço
	 * @throws ConflictException pré-condição não atendida (códigos acima), com detalhes sem dado pessoal
	 */
	static OptimizationSnapshot build(Route route, List<UUID> sequence, List<UUID> completionOrder,
			StoredRequest request, LocalTime departure, int defaultServiceTimeS) {
		if (sequence.isEmpty()) {
			throw new ConflictException(NO_STOPS);
		}
		List<Stop> ordered = sequence.stream().map(id -> route.stop(id).orElseThrow()).toList();
		List<UUID> missing = ordered.stream().filter(s -> !s.isSettled() && s.location().isEmpty()).map(Stop::getId)
			.toList();
		if (!missing.isEmpty()) {
			throw new ConflictException(STOPS_WITHOUT_LOCATION, Map.of("stopIds", missing, "count", missing.size()));
		}
		boolean anySettled = ordered.stream().anyMatch(Stop::isSettled);
		if (request.kind() == Kind.OPTIMIZE && anySettled) {
			throw new ConflictException(ROUTE_IN_PROGRESS); // use REOPTIMIZE: preserva o histórico real
		}
		Coordinate origin;
		if (request.kind() == Kind.REOPTIMIZE) {
			if (request.currentPosition() == null) {
				throw new ConflictException(CURRENT_POSITION_REQUIRED);
			}
			origin = new Coordinate(request.currentPosition().lat(), request.currentPosition().lng());
		}
		else {
			origin = coordinate(route.getStart()).orElseThrow(() -> new ConflictException(ROUTE_START_REQUIRED));
		}
		Coordinate originalStart = coordinate(route.getStart()).orElse(null);
		EndMode endMode = EndMode.valueOf(route.getEndMode().name());
		if (endMode == EndMode.RETURN_TO_START && originalStart == null) {
			throw new ConflictException(ROUTE_START_REQUIRED);
		}

		List<Visit> visits = new ArrayList<>();
		Map<UUID, Boolean> building = new java.util.HashMap<>();
		for (Stop s : ordered) {
			Integer start = null;
			Integer end = null;
			if (s.getWindowStart() != null) {
				start = (int) Duration.between(departure, s.getWindowStart()).toSeconds();
				end = (int) Duration.between(departure, s.getWindowEnd()).toSeconds();
			}
			int service = s.getServiceTimeS() != null ? s.getServiceTimeS() : defaultServiceTimeS;
			visits.add(new Visit(s.getId().toString(), service, start, end, s.getLockedPosition(), s.isSettled(), true));
			building.put(s.getId(), s.location().map(l -> l.isBuilding()).orElse(false));
		}
		// Histórico real: paradas concluídas na ordem dos eventos; as sem evento (canceladas) pela sequência.
		Set<UUID> settled = new HashSet<>(ordered.stream().filter(Stop::isSettled).map(Stop::getId).toList());
		List<UUID> history = new ArrayList<>(completionOrder.stream().filter(settled::contains).toList());
		ordered.stream().filter(Stop::isSettled).map(Stop::getId).filter(id -> !history.contains(id)).forEach(history::add);

		Set<FutureRoute.Approval> approvals = new HashSet<>();
		request.approvals().forEach(a -> approvals
			.add(new FutureRoute.Approval(a.stopId().toString(), ConstraintConflict.Type.valueOf(a.constraint()))));
		FutureRoute future = FutureRoute.plan(visits, history.stream().map(UUID::toString).toList(),
				sequence.stream().map(UUID::toString).toList(), endMode, 0, approvals);
		if (!future.pendingDecisions().isEmpty()) {
			List<Map<String, Object>> conflicts = future.pendingDecisions().stream()
				.map(c -> Map.<String, Object>of("stopId", c.visitId(), "constraint", c.type().name()))
				.toList();
			throw new ConflictException(CONSTRAINT_DECISION_REQUIRED,
					Map.of("conflicts", conflicts, "routeRevision", route.getRevision()));
		}

		List<Coordinate> points = new ArrayList<>();
		for (FutureRoute.Point p : future.matrixPoints()) {
			switch (p) {
				case FutureRoute.CurrentPosition c -> points.add(origin);
				case FutureRoute.VisitPoint v -> {
					var loc = route.stop(UUID.fromString(v.visitId())).orElseThrow().location().orElseThrow();
					points.add(new Coordinate(loc.lat().doubleValue(), loc.lng().doubleValue()));
				}
				case FutureRoute.EndPointRef e -> points.add(switch (e.endPoint()) {
					case ORIGINAL_START -> originalStart;
					case FIXED_END -> coordinate(route.getEnd()).orElseThrow(() -> new ConflictException("ROUTE_END_REQUIRED"));
					case NONE -> throw new IllegalStateException();
				});
			}
		}
		return new OptimizationSnapshot(route.getId(), route.getRevision(), request.kind(), future, List.copyOf(points),
				List.copyOf(history), Map.copyOf(building));
	}

	private static java.util.Optional<Coordinate> coordinate(GeoPoint p) {
		return p == null || p.lat() == null ? java.util.Optional.empty()
				: java.util.Optional.of(new Coordinate(p.lat().doubleValue(), p.lng().doubleValue()));
	}

}
