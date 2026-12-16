package br.dev.deliveryintelligence.routes.planning;

import java.lang.management.ManagementFactory;
import java.time.Clock;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import org.springframework.transaction.support.TransactionTemplate;

import br.dev.deliveryintelligence.optimization.Objective;
import br.dev.deliveryintelligence.optimization.OptimizationConcurrencyLimiter;
import br.dev.deliveryintelligence.optimization.OptimizationProblem;
import br.dev.deliveryintelligence.optimization.OptimizationResult;
import br.dev.deliveryintelligence.optimization.RouteOptimizer;
import br.dev.deliveryintelligence.optimization.SolverLimits;
import br.dev.deliveryintelligence.platform.ConflictException;
import br.dev.deliveryintelligence.routes.domain.Route;
import br.dev.deliveryintelligence.routes.infra.RouteRepository;
import br.dev.deliveryintelligence.routes.planning.OptimizationModel.Geometry;
import br.dev.deliveryintelligence.routes.planning.OptimizationModel.Proposal;
import br.dev.deliveryintelligence.routes.planning.OptimizationModel.Status;
import br.dev.deliveryintelligence.routes.planning.OptimizationModel.StoredRequest;
import br.dev.deliveryintelligence.routes.planning.OptimizationModel.Timings;
import br.dev.deliveryintelligence.routing.Coordinate;
import br.dev.deliveryintelligence.routing.DistanceMatrixPort;
import br.dev.deliveryintelligence.routing.RoutePath;
import br.dev.deliveryintelligence.routing.RoutingPort;
import br.dev.deliveryintelligence.routing.RoutingUnavailableException;
import br.dev.deliveryintelligence.routing.TravelMatrix;
import br.dev.deliveryintelligence.users.UserDefaults;
import io.micrometer.core.instrument.Gauge;
import io.micrometer.core.instrument.MeterRegistry;
import tools.jackson.databind.json.JsonMapper;

/**
 * Executa a fila de otimização (CTO REVIEW 005, Missões 5–7). Por pedido: fotografia da rota (transação curta) →
 * matriz OSRM → {@link RouteOptimizer} (OR-Tools + baselines, todos pelo validador) → geometria OSRM → grava a
 * proposta (transação curta). NENHUMA transação fica aberta durante OSRM ou OR-Tools. Entre as fases confere se o pedido
 * foi cancelado; ao gravar, se a rota mudou (revisão do banco) o resultado vira {@code STALE}. Batimento periódico;
 * pedidos de workers que caíram voltam para a fila ({@link #recover()}).
 */
@Component
public class OptimizationWorker {

	private static final Logger log = LoggerFactory.getLogger(OptimizationWorker.class);

	static final long CANCEL_CHECK_MS = 250;

	static final String WORKER_ID = "w-" + ManagementFactory.getRuntimeMXBean().getName() + "-"
			+ UUID.randomUUID().toString().substring(0, 8);

	private final OptimizationRunStore store;

	private final RouteRepository routes;

	private final OptimizationService service;

	private final UserDefaults userDefaults;

	private final DistanceMatrixPort matrixPort;

	private final RoutingPort routingPort;

	private final OptimizationProperties props;

	private final JsonMapper json;

	private final TransactionTemplate tx;

	private final Clock clock;

	private final MeterRegistry meters;

	private final RouteOptimizer optimizer = new RouteOptimizer();

	private final OptimizationConcurrencyLimiter limiter;

	private final ExecutorService executor;

	private final ScheduledExecutorService heartbeats = Executors.newSingleThreadScheduledExecutor(r -> {
		Thread t = new Thread(r, "optimization-heartbeat");
		t.setDaemon(true);
		return t;
	});

	/** Tentativas em andamento nesta instância: id → número da tentativa (fencing do heartbeat). */
	private final Map<UUID, Integer> running = new ConcurrentHashMap<>();

	private final AtomicInteger queueSize = new AtomicInteger();

	OptimizationWorker(OptimizationRunStore store, RouteRepository routes, OptimizationService service,
			UserDefaults userDefaults, DistanceMatrixPort matrixPort, RoutingPort routingPort,
			OptimizationProperties props, JsonMapper json, TransactionTemplate tx, Clock clock, MeterRegistry meters) {
		this.store = store;
		this.routes = routes;
		this.service = service;
		this.userDefaults = userDefaults;
		this.matrixPort = matrixPort;
		this.routingPort = routingPort;
		this.props = props;
		this.json = json;
		this.tx = tx;
		this.clock = clock;
		this.meters = meters;
		this.limiter = new OptimizationConcurrencyLimiter(props.instanceCap());
		this.executor = Executors.newFixedThreadPool(props.instanceCap(), r -> {
			Thread t = new Thread(r, "optimization-worker");
			t.setDaemon(true);
			return t;
		});
		Gauge.builder("di.optimization.queue.size", queueSize, AtomicInteger::get).register(meters);
		Gauge.builder("di.optimization.running.local", running, Map::size).register(meters);
		heartbeats.scheduleAtFixedRate(this::beat, props.heartbeat().toMillis(), props.heartbeat().toMillis(),
				TimeUnit.MILLISECONDS);
	}

	@Scheduled(fixedDelayString = "${di.optimization.poll:1s}", initialDelayString = "${di.optimization.initial-delay:5s}")
	void scheduled() {
		if (!props.workerEnabled()) {
			return;
		}
		recover();
		while (limiter.available() > 0) {
			Optional<OptimizationRunStore.Run> run = claim();
			if (run.isEmpty()) {
				break;
			}
			var permit = limiter.tryAcquire(run.get().id());
			if (permit.isEmpty()) {
				store.requeueOrFail(run.get().id(), WORKER_ID, run.get().attempts(), "INSTANCE_BUSY", clock.instant());
				break;
			}
			executor.submit(() -> {
				try (var p = permit.get()) {
					execute(run.get());
				}
			});
		}
	}

	/** Recupera pedidos presos (worker caiu) e expira os que ficaram tempo demais na fila. */
	public int recover() {
		Instant now = clock.instant();
		int n = tx.execute(s -> store.recoverStale(now.minus(props.staleAfter()), now) + store.expire(now));
		queueSize.set(store.queued());
		return n;
	}

	/** Reivindica e executa UM pedido nesta thread (testes e benchmark). false = fila vazia ou teto global. */
	public boolean processNext() {
		Optional<OptimizationRunStore.Run> run = claim();
		run.ifPresent(this::execute);
		return run.isPresent();
	}

	private Optional<OptimizationRunStore.Run> claim() {
		return tx.execute(s -> store.claimNext(WORKER_ID, props.maxRunningGlobal(), clock.instant()));
	}

	private void beat() {
		Instant now = clock.instant();
		for (var entry : running.entrySet()) {
			UUID id = entry.getKey();
			try {
				store.heartbeat(id, WORKER_ID, entry.getValue(), now);
			}
			catch (RuntimeException e) {
				log.warn("optimization.heartbeat_failed run={} error={}", id, e.getClass().getSimpleName());
			}
		}
	}

	/** Uma execução completa. Nunca deixa o pedido em RUNNING ao sair (exceto se a JVM morrer: aí {@link #recover}). */
	void execute(OptimizationRunStore.Run run) {
		running.put(run.id(), run.attempts());
		long t0 = System.nanoTime();
		long queueMs = run.startedAt() == null ? 0 : Math.max(0, run.startedAt().toEpochMilli() - run.queuedAt().toEpochMilli());
		try {
			StoredRequest request = json.readValue(run.requestJson(), StoredRequest.class);

			// 1. fotografia (transação curta, leitura)
			long s0 = System.nanoTime();
			OptimizationSnapshot snapshot = tx.execute(s -> {
				Route route = routes.findByIdAndUserIdAndArchivedAtIsNull(run.routeId(), run.userId()).orElse(null);
				if (route == null) {
					return null;
				}
				return OptimizationSnapshot.build(route, service.sequence(route), store.completionOrder(run.routeId()),
						request, request.departureTime(), userDefaults.defaultServiceTimeS(run.userId()));
			});
			long snapshotMs = ms(s0);
			if (snapshot == null) {
				finish(run, Status.FAILED, "ROUTE_NOT_FOUND", Map.of());
				return;
			}
			if (snapshot.routeRevision() != run.routeRevision()) {
				finish(run, Status.STALE, "ROUTE_CHANGED_BEFORE_START", Map.of());
				return;
			}
			if (cancelled(run)) {
				return;
			}

			// 2. matriz (OSRM, fora de transação)
			long m0 = System.nanoTime();
			TravelMatrix matrix = snapshot.points().size() >= 2 ? matrixPort.matrix(snapshot.points()) : null;
			long matrixMs = ms(m0);
			if (cancelled(run)) {
				return;
			}

			// 3. otimização + validação independente (OR-Tools, fora de transação)
			long o0 = System.nanoTime();
			var prepared = snapshot.future().problem(matrix == null ? singlePoint() : matrix);
			OptimizationProblem problem = prepared.problem();
			OptimizationResult result = optimizer.optimize(problem, Objective.valueOf(run.objective()),
					SolverLimits.defaults(), stopSignal(run));
			long optimizeMs = ms(o0);
			if (cancelled(run)) {
				return;
			}

			// 4. geometria (OSRM; falha não invalida a proposta)
			long g0 = System.nanoTime();
			Geometry geometry = null;
			List<String> notes = new ArrayList<>();
			try {
				List<Coordinate> ordered = orderedPoints(snapshot, problem, result);
				if (ordered.size() >= 2) {
					RoutePath path = routingPort.route(ordered);
					geometry = new Geometry(path.geometryPolyline6(), path.distanceMeters(), path.durationSeconds());
				}
			}
			catch (RuntimeException e) {
				notes.add("GEOMETRY_UNAVAILABLE");
			}
			long geometryMs = ms(g0);

			Map<String, Object> matrixInfo = Map.of("points", snapshot.points().size(), "provider",
					matrix == null ? "none" : matrix.provider(), "freeFlow", matrix == null || matrix.freeFlow(),
					"poorlySnappedPoints", matrix == null ? 0 : matrix.poorlySnapped(150).size());
			Timings timings = new Timings(queueMs, snapshotMs, matrixMs, optimizeMs, geometryMs, ms(t0));
			Proposal proposal = ProposalBuilder.build(snapshot, problem, result, geometry, timings, matrixInfo, notes);

			// 5. grava (transação curta): obsoleta se a rota mudou durante o cálculo
			boolean stale = store.routeRevision(run.routeId()) != run.routeRevision();
			finish(run, stale ? Status.STALE : Status.SUCCEEDED, stale ? "ROUTE_CHANGED_DURING_OPTIMIZATION" : null,
					proposal);
			meters.timer("di.optimization.phase", "phase", "matrix").record(java.time.Duration.ofMillis(matrixMs));
			meters.timer("di.optimization.phase", "phase", "optimize").record(java.time.Duration.ofMillis(optimizeMs));
			meters.timer("di.optimization.phase", "phase", "total").record(java.time.Duration.ofMillis(ms(t0)));
		}
		catch (RoutingUnavailableException e) {
			boolean requeued = store.requeueOrFail(run.id(), WORKER_ID, run.attempts(), "ROUTING_UNAVAILABLE",
					clock.instant());
			log.warn("optimization.routing_unavailable run={} requeuedOrFailed={}", run.id(), requeued);
		}
		catch (ConflictException e) {
			// pré-condição deixou de valer (paradas sem local, decisão pendente…): explica sem dado pessoal
			finish(run, Status.FAILED, e.code(), e.details());
		}
		catch (RuntimeException e) {
			log.warn("optimization.failed run={} error={}", run.id(), e.getClass().getSimpleName());
			finish(run, Status.FAILED, "INTERNAL_ERROR", Map.of());
		}
		finally {
			running.remove(run.id(), run.attempts());
			meters.counter("di.optimization.runs", "worker", "local").increment();
		}
	}

	/** Cancelada, recuperada ou retomada por outra tentativa: esta tentativa não vale mais. */
	private boolean cancelled(OptimizationRunStore.Run run) {
		return !store.holds(run.id(), WORKER_ID, run.attempts());
	}

	/**
	 * Para o OR-Tools no meio da busca quando a tentativa deixa de valer (cancelamento: CTO REVIEW 006, Missão 4).
	 * O solver consulta isto com muita frequência: o banco é lido no máximo a cada {@code CANCEL_CHECK_MS}.
	 */
	private java.util.function.BooleanSupplier stopSignal(OptimizationRunStore.Run run) {
		java.util.concurrent.atomic.AtomicLong nextCheck = new java.util.concurrent.atomic.AtomicLong();
		java.util.concurrent.atomic.AtomicBoolean stop = new java.util.concurrent.atomic.AtomicBoolean();
		return () -> {
			long now = System.nanoTime();
			if (!stop.get() && now >= nextCheck.get()) {
				nextCheck.set(now + CANCEL_CHECK_MS * 1_000_000);
				try {
					stop.set(cancelled(run));
				}
				catch (RuntimeException e) {
					// banco indisponível: continua até o limite de tempo; o término verifica de novo
				}
			}
			return stop.get();
		};
	}

	private void finish(OptimizationRunStore.Run run, Status to, String errorCode, Object result) {
		String body = result == null ? null : json.writeValueAsString(result);
		boolean done = store.finish(run.id(), WORKER_ID, run.attempts(), to, errorCode, body, clock.instant());
		if (!done) {
			log.info("optimization.result_discarded run={} reason=STATE_CHANGED", run.id()); // cancelado/recuperado
		}
	}

	/** Pontos na ordem escolhida: origem, paradas futuras escolhidas, destino (se houver). */
	private static List<Coordinate> orderedPoints(OptimizationSnapshot snapshot, OptimizationProblem problem,
			OptimizationResult result) {
		List<Coordinate> out = new ArrayList<>();
		out.add(snapshot.points().get(0));
		if (result.sequence() != null) {
			for (String id : result.sequence()) {
				out.add(snapshot.points().get(problem.nodeOf(id)));
			}
		}
		if (problem.endNode() > 0) {
			out.add(snapshot.points().get(problem.endNode()));
		}
		return out;
	}

	/** Rota sem paradas futuras e sem destino: matriz 1×1. */
	private static TravelMatrix singlePoint() {
		return new TravelMatrix(new long[][] { { 0 } }, new long[][] { { 0 } }, "none", true);
	}

	private static long ms(long startNanos) {
		return (System.nanoTime() - startNanos) / 1_000_000;
	}

}
