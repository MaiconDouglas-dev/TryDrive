package br.dev.deliveryintelligence.routes.planning;

import java.time.Clock;
import java.time.Instant;
import java.util.HashSet;
import java.util.Map;
import java.util.UUID;

import org.springframework.stereotype.Service;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.support.TransactionTemplate;

import br.dev.deliveryintelligence.platform.ConflictException;
import br.dev.deliveryintelligence.platform.NotFoundException;
import br.dev.deliveryintelligence.platform.Uuid7;
import br.dev.deliveryintelligence.routes.application.RouteService;
import br.dev.deliveryintelligence.routes.application.RouteViews.RouteDetails;
import br.dev.deliveryintelligence.routes.domain.Route;
import br.dev.deliveryintelligence.routes.domain.RouteVersion;
import br.dev.deliveryintelligence.routes.infra.RouteRepository;
import br.dev.deliveryintelligence.routes.infra.RouteVersionRepository;
import br.dev.deliveryintelligence.routes.planning.OptimizationModel.Kind;
import br.dev.deliveryintelligence.routes.planning.OptimizationModel.Proposal;
import br.dev.deliveryintelligence.routes.planning.OptimizationModel.Status;
import tools.jackson.databind.json.JsonMapper;

/**
 * Aplicar uma proposta (CTO REVIEW 005, Missões 7–8): só por pedido explícito do usuário, atomicamente (linha da rota
 * travada) e só se o resultado continua válido para a rota ATUAL — mesma revisão do banco, solução viável, ainda não
 * aplicada. Cria uma versão IMUTÁVEL com ordem, objetivo, estratégia, qualidade, métricas, violações, conflitos
 * aprovados, baselines, geometria e o id da execução; a versão anterior fica no histórico.
 */
@Service
public class OptimizationApplyService {

	public static final String OPTIMIZATION_STALE = "OPTIMIZATION_STALE";

	public static final String OPTIMIZATION_NOT_APPLICABLE = "OPTIMIZATION_NOT_APPLICABLE";

	public static final String OPTIMIZATION_ALREADY_APPLIED = "OPTIMIZATION_ALREADY_APPLIED";

	public static final String RESULT_INFEASIBLE = "RESULT_INFEASIBLE";

	private final OptimizationRunStore store;

	private final RouteRepository routes;

	private final RouteVersionRepository versions;

	private final RouteService routeService;

	private final JsonMapper json;

	private final Clock clock;

	private final TransactionTemplate tx;

	private final TransactionTemplate separate;

	OptimizationApplyService(OptimizationRunStore store, RouteRepository routes, RouteVersionRepository versions,
			RouteService routeService, JsonMapper json, Clock clock, PlatformTransactionManager txm) {
		this.store = store;
		this.routes = routes;
		this.versions = versions;
		this.routeService = routeService;
		this.json = json;
		this.clock = clock;
		this.tx = new TransactionTemplate(txm);
		this.separate = new TransactionTemplate(txm);
		this.separate.setPropagationBehavior(TransactionDefinition.PROPAGATION_REQUIRES_NEW);
	}

	public RouteDetails apply(UUID userId, UUID routeId, UUID runId) {
		try {
			return tx.execute(s -> doApply(userId, routeId, runId));
		}
		catch (StaleResult e) {
			separate.executeWithoutResult(s -> store.markStale(runId)); // fica registrado mesmo com o rollback
			throw new ConflictException(OPTIMIZATION_STALE, Map.of("routeRevision", e.currentRevision));
		}
	}

	private static final class StaleResult extends RuntimeException {

		final long currentRevision;

		StaleResult(long currentRevision) {
			super(null, null, false, false);
			this.currentRevision = currentRevision;
		}

	}

	private RouteDetails doApply(UUID userId, UUID routeId, UUID runId) {
		long revision = store.lockRouteRevision(routeId, userId).orElseThrow(() -> new NotFoundException("Route"));
		var run = store.find(runId, routeId, userId).orElseThrow(() -> new NotFoundException("Optimization"));
		if (run.appliedAt() != null) {
			throw new ConflictException(OPTIMIZATION_ALREADY_APPLIED);
		}
		if (run.status() == Status.STALE) {
			throw new StaleResult(revision);
		}
		if (run.status() != Status.SUCCEEDED) {
			throw new ConflictException(OPTIMIZATION_NOT_APPLICABLE, Map.of("status", run.status().name()));
		}
		Proposal proposal = json.readValue(run.resultJson(), Proposal.class);
		if ("INFEASIBLE".equals(proposal.quality())) {
			throw new ConflictException(RESULT_INFEASIBLE); // rota inviável nunca vira a rota executável
		}
		if (revision != run.routeRevision()) {
			throw new StaleResult(revision);
		}
		Route route = routes.findByIdAndUserIdAndArchivedAtIsNull(routeId, userId).orElseThrow();
		RouteVersion current = versions.findByIdAndRouteId(route.getCurrentVersionId(), routeId).orElseThrow();
		if (!new HashSet<>(current.getStopIds()).equals(new HashSet<>(proposal.sequence()))
				|| current.getStopIds().size() != proposal.sequence().size()) {
			throw new StaleResult(revision); // garantia extra: mesmas paradas, nenhuma perdida ou duplicada
		}
		Instant now = clock.instant();
		var m = proposal.metrics();
		RouteVersion version = versions.save(RouteVersion.optimized(Uuid7.next(now), routeId, current.getNumber() + 1,
				run.kind() == Kind.REOPTIMIZE ? RouteVersion.Kind.REOPTIMIZED : RouteVersion.Kind.OPTIMIZED,
				RouteVersion.Quality.valueOf(proposal.quality()), proposal.sequence(), current.getId(), runId,
				new RouteVersion.Metrics(proposal.objective(), proposal.strategy(), m.distanceM(), m.durationS(),
						m.travelS(), m.serviceS(), m.waitS(), m.lateS()),
				json.writeValueAsString(proposal), now));
		route.currentVersion(version.getId(), now);
		routes.saveAndFlush(route);
		if (!store.markApplied(runId, version.getId(), now)) {
			throw new ConflictException(OPTIMIZATION_ALREADY_APPLIED);
		}
		return routeService.get(userId, routeId);
	}

}
