package br.dev.deliveryintelligence.routes.planning;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.time.Clock;
import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalTime;
import java.time.ZoneId;
import java.util.HexFormat;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import br.dev.deliveryintelligence.platform.ConflictException;
import br.dev.deliveryintelligence.platform.InvalidInputException;
import br.dev.deliveryintelligence.platform.NotFoundException;
import br.dev.deliveryintelligence.platform.ServiceUnavailableException;
import br.dev.deliveryintelligence.platform.TooManyRequestsException;
import br.dev.deliveryintelligence.platform.Uuid7;
import br.dev.deliveryintelligence.routes.domain.Route;
import br.dev.deliveryintelligence.routes.domain.RouteVersion;
import br.dev.deliveryintelligence.routes.infra.RouteRepository;
import br.dev.deliveryintelligence.routes.infra.RouteVersionRepository;
import br.dev.deliveryintelligence.routes.planning.OptimizationModel.Kind;
import br.dev.deliveryintelligence.routes.planning.OptimizationModel.Proposal;
import br.dev.deliveryintelligence.routes.planning.OptimizationModel.RunView;
import br.dev.deliveryintelligence.routes.planning.OptimizationModel.Status;
import br.dev.deliveryintelligence.routes.planning.OptimizationModel.StoredRequest;
import br.dev.deliveryintelligence.subscriptions.Entitlement;
import br.dev.deliveryintelligence.subscriptions.Entitlements;
import br.dev.deliveryintelligence.users.UserDefaults;
import tools.jackson.databind.json.JsonMapper;

/**
 * API assíncrona de otimização (CTO REVIEW 005, Missões 5–6). O pedido é validado e enfileirado numa transação curta
 * (202); quem resolve é o {@link OptimizationWorker}. Limites: 1 ativa por rota (índice único), ativas e diárias por
 * usuário (entitlements), teto global da fila; trava por usuário no banco, válida entre instâncias. Idempotência por
 * {@code Idempotency-Key} com impressão do pedido.
 */
@Service
public class OptimizationService {

	public static final String OPTIMIZATION_ACTIVE_LIMIT = "OPTIMIZATION_ACTIVE_LIMIT";

	public static final String OPTIMIZATION_DAILY_LIMIT = "OPTIMIZATION_DAILY_LIMIT";

	public static final String OPTIMIZATION_QUEUE_FULL = "OPTIMIZATION_QUEUE_FULL";

	public static final String OPTIMIZATION_ALREADY_ACTIVE = "OPTIMIZATION_ALREADY_ACTIVE";

	public static final String IDEMPOTENCY_KEY_REUSED = "IDEMPOTENCY_KEY_REUSED";

	public static final String RELAXATION_OUTDATED = "RELAXATION_OUTDATED";

	public static final String OPTIMIZATION_NOT_CANCELLABLE = "OPTIMIZATION_NOT_CANCELLABLE";

	static final ZoneId SERVICE_ZONE = ZoneId.of("America/Sao_Paulo");

	private final OptimizationRunStore store;

	private final RouteRepository routes;

	private final RouteVersionRepository versions;

	private final Entitlements entitlements;

	private final UserDefaults userDefaults;

	private final OptimizationProperties props;

	private final JsonMapper json;

	private final Clock clock;

	OptimizationService(OptimizationRunStore store, RouteRepository routes, RouteVersionRepository versions,
			Entitlements entitlements, UserDefaults userDefaults, OptimizationProperties props, JsonMapper json,
			Clock clock) {
		this.store = store;
		this.routes = routes;
		this.versions = versions;
		this.entitlements = entitlements;
		this.userDefaults = userDefaults;
		this.props = props;
		this.json = json;
		this.clock = clock;
	}

	/** Pedido do cliente. {@code departureTime} opcional (padrão: agora no dia de hoje; 08:00 em outro dia). */
	public record Request(Kind kind, String objective, LocalTime departureTime, OptimizationModel.Point currentPosition,
			List<OptimizationModel.Approval> approvals) {

		@Override
		public String toString() {
			return "Request[" + kind + "]";
		}
	}

	/** {@code created=false}: a mesma chave de idempotência devolveu o pedido já existente. */
	public record Accepted(RunView run, boolean created) {
	}

	@Transactional
	public Accepted request(UUID userId, UUID routeId, Request request, String idempotencyKey) {
		Kind kind = request.kind() == null ? Kind.OPTIMIZE : request.kind();
		String objective = request.objective() == null ? "DURATION" : request.objective();
		InvalidInputException.check(objective.equals("DURATION") || objective.equals("DISTANCE"), "objective",
				"Use DURATION ou DISTANCE.");
		InvalidInputException.check(idempotencyKey == null || (idempotencyKey.length() <= 100 && !idempotencyKey.isBlank()),
				"Idempotency-Key", "Até 100 caracteres.");
		if (request.currentPosition() != null) {
			var p = request.currentPosition();
			InvalidInputException.check(Double.isFinite(p.lat()) && Double.isFinite(p.lng()) && p.lat() >= -90
					&& p.lat() <= 90 && p.lng() >= -180 && p.lng() <= 180, "currentPosition",
					"Latitude entre -90 e 90 e longitude entre -180 e 180.");
		}
		Route route = owned(userId, routeId);
		store.lockUser(userId); // limites por usuário corretos entre instâncias
		List<OptimizationModel.Approval> approvals = request.approvals() == null ? List.of() : request.approvals();
		for (var a : approvals) {
			InvalidInputException.check(a.stopId() != null && a.constraint() != null, "approvals",
					"Cada aprovação precisa de stopId e constraint.");
			// tipo desconhecido ou que não pede decisão = 400 (antes: IllegalArgumentException → 500)
			InvalidInputException.check(java.util.Arrays.stream(br.dev.deliveryintelligence.optimization.ConstraintConflict.Type.values())
				.anyMatch(t -> t.name().equals(a.constraint()) && t.requiresDecision()), "approvals",
					"constraint deve ser uma restrição que exige decisão.");
		}
		StoredRequest stored = new StoredRequest(kind, objective, departure(route, request.departureTime()),
				request.currentPosition(), approvals, route.getRevision());
		String requestJson = json.writeValueAsString(stored);
		String hash = sha256(json.writeValueAsString(new StoredRequest(kind, objective, request.departureTime(),
				request.currentPosition(), approvals, 0)) + "|" + routeId);

		if (idempotencyKey != null) {
			var existing = store.byIdempotencyKey(userId, idempotencyKey);
			if (existing.isPresent()) {
				if (!existing.get().requestHash().equals(hash)) {
					throw new ConflictException(IDEMPOTENCY_KEY_REUSED);
				}
				return new Accepted(view(existing.get()), false);
			}
		}
		// Só depois do replay: o reenvio idêntico de um pedido já aceito devolve o original (que fica STALE) mesmo
		// que a rota tenha mudado. Para um pedido NOVO, aprovação dada sobre outra revisão não vale (CTO REVIEW 005/007).
		for (var a : approvals) {
			if (a.routeRevision() != route.getRevision()) {
				throw new ConflictException(RELAXATION_OUTDATED, Map.of("routeRevision", route.getRevision()));
			}
		}

		// Valida AGORA (sem matriz) o que dá para validar: locais, partida, conflitos que exigem decisão.
		OptimizationSnapshot.build(route, sequence(route), store.completionOrder(routeId), stored,
				stored.departureTime(), userDefaults.defaultServiceTimeS(userId));

		int maxActive = entitlements.limit(userId, Entitlement.OPTIMIZATION_MAX_ACTIVE);
		if (store.activeForUser(userId) >= maxActive) {
			throw new TooManyRequestsException(OPTIMIZATION_ACTIVE_LIMIT, Map.of("limit", maxActive));
		}
		int daily = entitlements.limit(userId, Entitlement.OPTIMIZATION_DAILY_RUNS);
		Instant startOfDay = LocalDate.now(clock.withZone(SERVICE_ZONE)).atStartOfDay(SERVICE_ZONE).toInstant();
		if (store.requestedSince(userId, startOfDay) >= daily) {
			throw new TooManyRequestsException(OPTIMIZATION_DAILY_LIMIT, Map.of("limit", daily));
		}
		store.lockQueue(); // teto global consistente entre usuários simultâneos (até o commit)
		if (store.queued() >= props.maxQueuedGlobal()) {
			throw new ServiceUnavailableException(OPTIMIZATION_QUEUE_FULL);
		}
		Instant now = clock.instant();
		UUID id = Uuid7.next(now);
		try {
			store.insert(id, routeId, userId, kind, objective, route.getRevision(), requestJson, hash, idempotencyKey,
					props.maxAttempts(), now, now.plus(props.queueTtl()));
		}
		catch (org.springframework.dao.DuplicateKeyException e) {
			throw new ConflictException(OPTIMIZATION_ALREADY_ACTIVE); // índice único: uma ativa por rota
		}
		return new Accepted(view(store.get(id).orElseThrow()), true);
	}

	@Transactional(readOnly = true)
	public RunView get(UUID userId, UUID routeId, UUID runId) {
		owned(userId, routeId);
		return view(store.find(runId, routeId, userId).orElseThrow(() -> new NotFoundException("Optimization")));
	}

	/** Cancela se ainda na fila ou rodando; o resultado de uma execução cancelada nunca é gravado nem aplicável. */
	@Transactional
	public RunView cancel(UUID userId, UUID routeId, UUID runId) {
		owned(userId, routeId);
		var run = store.find(runId, routeId, userId).orElseThrow(() -> new NotFoundException("Optimization"));
		if (!store.cancel(run.id(), userId, clock.instant())) {
			throw new ConflictException(OPTIMIZATION_NOT_CANCELLABLE, Map.of("status", store.status(run.id()).name()));
		}
		return view(store.get(run.id()).orElseThrow());
	}

	// ---------- auxiliares ----------

	/** Partida: pedida; senão agora (rota de hoje) ou o padrão configurado (outro dia). */
	LocalTime departure(Route route, LocalTime requested) {
		if (requested != null) {
			return requested;
		}
		LocalDate today = LocalDate.now(clock.withZone(SERVICE_ZONE));
		return route.getServiceDate().equals(today) ? LocalTime.now(clock.withZone(SERVICE_ZONE)).withNano(0)
				: props.defaultDepartureTime();
	}

	List<UUID> sequence(Route route) {
		if (route.getCurrentVersionId() == null) {
			return List.of();
		}
		RouteVersion v = versions.findByIdAndRouteId(route.getCurrentVersionId(), route.getId()).orElseThrow();
		return List.copyOf(v.getStopIds());
	}

	Route owned(UUID userId, UUID routeId) {
		return routes.findByIdAndUserIdAndArchivedAtIsNull(routeId, userId)
			.orElseThrow(() -> new NotFoundException("Route"));
	}

	RunView view(OptimizationRunStore.Run run) {
		Proposal proposal = null;
		Map<String, Object> errorDetails = null;
		if (run.resultJson() != null) {
			if (run.status() == Status.SUCCEEDED || run.status() == Status.STALE) {
				proposal = json.readValue(run.resultJson(), Proposal.class);
			}
			else {
				@SuppressWarnings("unchecked")
				Map<String, Object> details = json.readValue(run.resultJson(), Map.class);
				errorDetails = details;
			}
		}
		return new RunView(run.id(), run.routeId(), run.kind(), run.objective(), run.status(), run.routeRevision(),
				run.attempts(), run.queuedAt(), run.startedAt(), run.finishedAt(), run.errorCode(), errorDetails, proposal,
				run.appliedVersionId(), run.appliedAt());
	}

	static String sha256(String value) {
		try {
			return HexFormat.of()
				.formatHex(MessageDigest.getInstance("SHA-256").digest(value.getBytes(StandardCharsets.UTF_8)));
		}
		catch (java.security.NoSuchAlgorithmException e) {
			throw new IllegalStateException(e);
		}
	}

}
