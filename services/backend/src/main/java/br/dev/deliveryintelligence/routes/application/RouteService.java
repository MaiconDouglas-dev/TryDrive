package br.dev.deliveryintelligence.routes.application;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.time.Clock;
import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalTime;
import java.time.ZoneId;
import java.time.temporal.ChronoUnit;
import java.util.ArrayList;
import java.util.HexFormat;
import java.util.List;
import java.util.UUID;

import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionTemplate;

import br.dev.deliveryintelligence.addresses.ImportCommits;
import br.dev.deliveryintelligence.platform.ConflictException;
import br.dev.deliveryintelligence.platform.EntitlementExceededException;
import br.dev.deliveryintelligence.platform.IdempotencyKeys;
import br.dev.deliveryintelligence.platform.InvalidInputException;
import br.dev.deliveryintelligence.platform.NotFoundException;
import br.dev.deliveryintelligence.platform.Uuid7;
import br.dev.deliveryintelligence.routes.application.RouteViews.CommitResult;
import br.dev.deliveryintelligence.routes.application.RouteViews.RouteDetails;
import br.dev.deliveryintelligence.routes.application.RouteViews.RouteSummary;
import br.dev.deliveryintelligence.routes.application.RouteViews.VersionView;
import br.dev.deliveryintelligence.routes.domain.Route;
import br.dev.deliveryintelligence.routes.domain.RouteVersion;
import br.dev.deliveryintelligence.routes.domain.StopAddress;
import br.dev.deliveryintelligence.routes.domain.StopPriority;
import br.dev.deliveryintelligence.routes.infra.RouteProperties;
import br.dev.deliveryintelligence.routes.infra.RouteRepository;
import br.dev.deliveryintelligence.routes.infra.RouteVersionRepository;
import br.dev.deliveryintelligence.subscriptions.Entitlement;
import br.dev.deliveryintelligence.subscriptions.Entitlements;
import br.dev.deliveryintelligence.vehicles.VehicleDirectory;

/** Planejamento de rotas. Toda operação recebe o dono; rota de outro usuário ou arquivada = 404. */
@Service
public class RouteService {

	/** Datas de serviço são do Brasil; o padrão da listagem usa o fuso de Brasília. */
	static final ZoneId SERVICE_ZONE = ZoneId.of("America/Sao_Paulo");

	static final int MAX_LIST_SPAN_DAYS = 366;

	/** Mesma chave com outro pedido de criação (CTO REVIEW 011-R1). */
	public static final String IDEMPOTENCY_KEY_REUSED = "IDEMPOTENCY_KEY_REUSED";

	private final RouteRepository routes;

	private final RouteVersionRepository versions;

	private final ImportCommits importCommits;

	private final VehicleDirectory vehicleDirectory;

	private final Entitlements entitlements;

	private final RouteProperties properties;

	private final Clock clock;

	private final TransactionTemplate tx;

	RouteService(RouteRepository routes, RouteVersionRepository versions, ImportCommits importCommits,
			VehicleDirectory vehicleDirectory, Entitlements entitlements, RouteProperties properties, Clock clock,
			PlatformTransactionManager transactions) {
		this.tx = new TransactionTemplate(transactions);
		this.routes = routes;
		this.versions = versions;
		this.importCommits = importCommits;
		this.vehicleDirectory = vehicleDirectory;
		this.entitlements = entitlements;
		this.properties = properties;
		this.clock = clock;
	}

	public RouteDetails create(UUID userId, Route.Plan plan) {
		return create(userId, plan, null);
	}

	/**
	 * Cria a rota. Com {@code idempotencyKey} (CTO REVIEW 011-R1), repetir a chave com o mesmo pedido devolve a mesma
	 * rota, também quando a primeira resposta se perdeu ou duas tentativas chegam juntas: o índice único decide a
	 * corrida e quem perde reavalia numa transação nova. Mesma chave com outro pedido: 409 IDEMPOTENCY_KEY_REUSED;
	 * rota da chave já arquivada: 404.
	 */
	public RouteDetails create(UUID userId, Route.Plan plan, String idempotencyKey) {
		InvalidInputException.check(idempotencyKey == null || idempotencyKey.matches("[A-Za-z0-9_.:-]{8,100}"),
				"Idempotency-Key", "De 8 a 100 caracteres: letras, números, _ . : -");
		if (idempotencyKey == null) {
			return tx.execute(status -> insert(userId, plan, null, null));
		}
		String fingerprint = fingerprint(plan);
		try {
			return tx.execute(status -> {
				RouteDetails replay = replayIfSameKey(userId, idempotencyKey, fingerprint);
				return replay != null ? replay : insert(userId, plan, idempotencyKey, fingerprint);
			});
		}
		catch (DataIntegrityViolationException ex) {
			RouteDetails replay = tx.execute(status -> replayIfSameKey(userId, idempotencyKey, fingerprint));
			if (replay == null) {
				throw ex;
			}
			return replay;
		}
	}

	private RouteDetails insert(UUID userId, Route.Plan plan, String idempotencyKey, String fingerprint) {
		checkVehicle(userId, plan);
		Instant now = clock.instant();
		Route route = routes
			.saveAndFlush(Route.create(Uuid7.next(now), userId, plan, now, idempotencyKey, fingerprint));
		return RouteDetails.of(route, null);
	}

	/** Null se a chave ainda não foi usada; a rota original se o pedido é o mesmo. */
	private RouteDetails replayIfSameKey(UUID userId, String idempotencyKey, String fingerprint) {
		var previous = routes.findByUserIdAndIdempotencyKey(userId, idempotencyKey);
		if (previous.isEmpty()) {
			return null;
		}
		Route route = previous.get();
		if (!fingerprint.equals(route.getRequestFingerprint())) {
			throw new ConflictException(IDEMPOTENCY_KEY_REUSED);
		}
		if (route.isArchived()) {
			throw new NotFoundException("Route");
		}
		return RouteDetails.of(route, null);
	}

	/** Conteúdo do pedido de criação, sem a chave. */
	static String fingerprint(Route.Plan plan) {
		try {
			return HexFormat.of().formatHex(
					MessageDigest.getInstance("SHA-256").digest(plan.toString().getBytes(StandardCharsets.UTF_8)));
		}
		catch (NoSuchAlgorithmException e) {
			throw new IllegalStateException(e);
		}
	}

	@Transactional(readOnly = true)
	public List<RouteSummary> list(UUID userId, LocalDate from, LocalDate to) {
		LocalDate today = LocalDate.now(clock.withZone(SERVICE_ZONE));
		LocalDate start = from != null ? from : today.minusDays(30);
		LocalDate end = to != null ? to : today.plusDays(30);
		InvalidInputException.check(!end.isBefore(start), "to", "Deve ser igual ou posterior a from.");
		InvalidInputException.check(ChronoUnit.DAYS.between(start, end) <= MAX_LIST_SPAN_DAYS, "to",
				"Intervalo máximo de " + MAX_LIST_SPAN_DAYS + " dias.");
		return routes.findAllByUserIdAndArchivedAtIsNullAndServiceDateBetweenOrderByServiceDateDescCreatedAtDesc(userId,
				start, end).stream().map(RouteSummary::of).toList();
	}

	@Transactional(readOnly = true)
	public RouteDetails get(UUID userId, UUID routeId) {
		Route route = owned(userId, routeId);
		return RouteDetails.of(route, current(route));
	}

	@Transactional
	public RouteDetails replacePlan(UUID userId, UUID routeId, Route.Plan plan, Long expectedVersion) {
		Route route = owned(userId, routeId);
		ConflictException.requireVersion(expectedVersion, route.getVersion());
		checkVehicle(userId, plan);
		route.replacePlan(plan, clock.instant());
		routes.saveAndFlush(route);
		return RouteDetails.of(route, current(route), routes.revisionOf(route.getId()));
	}

	@Transactional
	public void archive(UUID userId, UUID routeId) {
		owned(userId, routeId).archive(clock.instant());
	}

	/**
	 * Transforma um lote revisado em paradas e encomendas, numa única transação com a marcação do lote e a tentativa
	 * ({@code reviewedVersion} e {@code idempotencyKey}, obrigatórias: ADR-0011).
	 */
	@Transactional
	public CommitResult commitImport(UUID userId, UUID routeId, UUID batchId, Route.DuplicateParcelPolicy onDuplicate,
			Long reviewedVersion, String idempotencyKey) {
		InvalidInputException.check(reviewedVersion != null && reviewedVersion >= 0, "version",
				"Obrigatório: a versão revisada.");
		var intent = new ImportCommits.CommitIntent(routeId, reviewedVersion,
				ImportCommits.DuplicatePolicy.valueOf(onDuplicate.name()), IdempotencyKeys.require(idempotencyKey));
		Route route = owned(userId, routeId);
		List<Route.ImportedParcel> lines = importCommits.commit(userId, batchId, intent).stream()
			.map(l -> new Route.ImportedParcel(l.lineNo(), l.stopKey(),
					new StopAddress(l.street(), l.number(), l.district(), l.city(), l.state(), l.postalCode()),
					l.complement(), l.parcelId(),
					l.lat() == null ? null
							: new br.dev.deliveryintelligence.routes.domain.StopLocation(l.lat(), l.lng(), l.geoPrecision(),
									l.geoSource(), l.entrance()),
					basisOf(l.groupBasis(), l.stopKey())))
			.toList();
		List<Integer> duplicated = route.linesWithParcelAlreadyInRoute(lines);
		if (!duplicated.isEmpty()) {
			if (onDuplicate != Route.DuplicateParcelPolicy.SKIP) {
				throw new ConflictException(Route.PARCEL_ALREADY_IN_ROUTE, java.util.Map.of("lineNos", duplicated));
			}
			lines = lines.stream().filter(l -> !duplicated.contains(l.lineNo())).toList();
		}
		// Limite do plano (ADR-0008) antes do teto técnico; exceção desfaz também a marcação do lote.
		int planLimit = entitlements.limit(userId, Entitlement.ROUTE_MAX_STOPS);
		if (route.getStops().size() + route.newStopsFor(lines) > planLimit) {
			throw new EntitlementExceededException(Entitlement.ROUTE_MAX_STOPS.key(), planLimit);
		}
		Instant now = clock.instant();
		Route.ImportResult result = route.addImportedParcels(lines, batchId, properties.maxStopsPerRoute(),
				properties.mergeRadiusMeters(), () -> Uuid7.next(now), now);
		RouteVersion current = current(route);
		if (!result.newStopIds().isEmpty()) {
			List<UUID> sequence = new ArrayList<>(current == null ? List.of() : current.getStopIds());
			sequence.addAll(result.newStopIds());
			current = newVersion(route, current, RouteVersion.Kind.IMPORT, sequence, now);
		}
		routes.saveAndFlush(route);
		return new CommitResult(result.stopsCreated(), result.parcelsCreated(), result.mergedIntoExisting(), duplicated,
				RouteDetails.of(route, current, routes.revisionOf(route.getId())));
	}

	/** Ordem manual (US-502): cria uma versão nova; a anterior fica no histórico. */
	@Transactional
	public RouteDetails reorder(UUID userId, UUID routeId, List<UUID> stopIds, Long expectedVersion) {
		Route route = owned(userId, routeId);
		ConflictException.requireVersion(expectedVersion, route.getVersion());
		RouteVersion current = current(route);
		List<UUID> sequence = current == null ? List.of() : current.getStopIds();
		if (route.checkReorder(sequence, stopIds)) {
			Instant now = clock.instant();
			current = newVersion(route, current, RouteVersion.Kind.MANUAL, stopIds, now);
			routes.saveAndFlush(route);
		}
		return RouteDetails.of(route, current, routes.revisionOf(route.getId()));
	}

	@Transactional
	public RouteDetails planStop(UUID userId, UUID routeId, UUID stopId, StopPriority priority, boolean locked,
			LocalTime windowStart, LocalTime windowEnd, Integer serviceTimeS, String notes, Long expectedStopVersion) {
		Route route = owned(userId, routeId);
		var stop = route.stop(stopId).orElseThrow(() -> new NotFoundException("Stop"));
		ConflictException.requireVersion(expectedStopVersion, stop.getVersion());
		RouteVersion current = current(route);
		route.planStop(stopId, priority, locked, windowStart, windowEnd, serviceTimeS, notes,
				current == null ? List.of() : current.getStopIds(), clock.instant());
		routes.saveAndFlush(route);
		return RouteDetails.of(route, current, routes.revisionOf(route.getId()));
	}

	@Transactional(readOnly = true)
	public List<VersionView> versions(UUID userId, UUID routeId) {
		Route route = owned(userId, routeId);
		return versions.findAllByRouteIdOrderByNumberDesc(route.getId()).stream().map(VersionView::of).toList();
	}

	private RouteVersion newVersion(Route route, RouteVersion previous, RouteVersion.Kind kind, List<UUID> sequence,
			Instant now) {
		int number = previous == null ? 1 : previous.getNumber() + 1;
		RouteVersion version = versions.save(RouteVersion.of(Uuid7.next(now), route.getId(), number, kind, sequence, now));
		route.currentVersion(version.getId(), now);
		return version;
	}

	private RouteVersion current(Route route) {
		return route.getCurrentVersionId() == null ? null
				: versions.findByIdAndRouteId(route.getCurrentVersionId(), route.getId()).orElse(null);
	}

	private static br.dev.deliveryintelligence.routes.domain.Stop.GroupingBasis basisOf(String basis, String stopKey) {
		if (stopKey == null || basis == null || "SINGLE".equals(basis)) {
			return stopKey == null ? br.dev.deliveryintelligence.routes.domain.Stop.GroupingBasis.SINGLE
					: br.dev.deliveryintelligence.routes.domain.Stop.GroupingBasis.TEXTUAL_KEY;
		}
		return br.dev.deliveryintelligence.routes.domain.Stop.GroupingBasis.valueOf(basis);
	}

	/** Veículo alheio ou arquivado responde igual a inexistente (400 no campo), sem revelar posse. */
	private void checkVehicle(UUID userId, Route.Plan plan) {
		InvalidInputException.check(plan.vehicleId() == null || vehicleDirectory.isActiveVehicleOf(userId, plan.vehicleId()),
				"vehicleId", "Veículo não encontrado.");
	}

	private Route owned(UUID userId, UUID routeId) {
		return routes.findByIdAndUserIdAndArchivedAtIsNull(routeId, userId)
			.orElseThrow(() -> new NotFoundException("Route"));
	}

}
