package br.dev.deliveryintelligence.routes.domain;

import java.time.Instant;
import java.time.LocalDate;
import java.time.format.DateTimeFormatter;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.UUID;
import java.util.function.Supplier;

import jakarta.persistence.AttributeOverride;
import jakarta.persistence.AttributeOverrides;
import jakarta.persistence.CascadeType;
import jakarta.persistence.Column;
import jakarta.persistence.Embedded;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.Id;
import jakarta.persistence.OneToMany;
import jakarta.persistence.Table;
import jakarta.persistence.Version;

import br.dev.deliveryintelligence.platform.ConflictException;
import br.dev.deliveryintelligence.platform.InvalidInputException;
import br.dev.deliveryintelligence.platform.NotFoundException;

/** Rota de um dia (agregado): plano, paradas e encomendas. A ordem vive em {@link RouteVersion}. */
@Entity
@Table(name = "route")
public class Route {

	public static final String ROUTE_STOP_LIMIT = "ROUTE_STOP_LIMIT";

	public static final String LOCKED_POSITION_VIOLATED = "LOCKED_POSITION_VIOLATED";

	public static final String SETTLED_STOP_MOVED = "SETTLED_STOP_MOVED";

	private static final DateTimeFormatter DEFAULT_NAME = DateTimeFormatter.ofPattern("dd/MM/yyyy");

	public enum Status {

		/** Nenhuma encomenda saiu de PENDING. */
		PLANNING, IN_PROGRESS,
		/** Nenhuma encomenda precisa mais ir a um local. */
		COMPLETED

	}

	/** Dados editáveis da rota (semântica de PUT). */
	public record Plan(LocalDate serviceDate, String name, UUID vehicleId, GeoPoint start, EndMode endMode,
			GeoPoint end) {
	}

	/**
	 * Uma linha revisada da importação, pronta para virar encomenda. {@code location} nula só no modo sem localização
	 * obrigatória. {@code basis}: por que a linha está junto das outras do mesmo grupo.
	 */
	public record ImportedParcel(int lineNo, String stopKey, StopAddress address, String complement,
			String externalId, StopLocation location, Stop.GroupingBasis basis) {

		public ImportedParcel(int lineNo, String stopKey, StopAddress address, String complement, String externalId) {
			this(lineNo, stopKey, address, complement, externalId, null,
					stopKey == null ? Stop.GroupingBasis.SINGLE : Stop.GroupingBasis.TEXTUAL_KEY);
		}

		@Override
		public String toString() {
			return "ImportedParcel[" + lineNo + "]";
		}
	}

	public record ImportResult(List<UUID> newStopIds, int stopsCreated, int parcelsCreated, int mergedIntoExisting) {
	}

	public static final String PARCEL_ALREADY_IN_ROUTE = "PARCEL_ALREADY_IN_ROUTE";

	/** O que fazer com encomenda cujo id já está na rota (CTO REVIEW 002, item 3). Nunca duplica em silêncio. */
	public enum DuplicateParcelPolicy {

		/** Padrão: recusa o commit inteiro (409) informando as linhas. */
		REJECT,
		/** Pula essas linhas e informa quais foram puladas. */
		SKIP

	}

	@Id
	private UUID id;

	@Column(name = "user_id", nullable = false, updatable = false)
	private UUID userId;

	@Column(name = "service_date", nullable = false)
	private LocalDate serviceDate;

	@Column(nullable = false, length = 80)
	private String name;

	@Column(name = "vehicle_id")
	private UUID vehicleId;

	@Embedded
	@AttributeOverrides({ @AttributeOverride(name = "lat", column = @Column(name = "start_lat", precision = 9, scale = 6)),
			@AttributeOverride(name = "lng", column = @Column(name = "start_lng", precision = 9, scale = 6)),
			@AttributeOverride(name = "label", column = @Column(name = "start_label", length = 120)) })
	private GeoPoint start;

	@Enumerated(EnumType.STRING)
	@Column(name = "end_mode", nullable = false, length = 20)
	private EndMode endMode;

	@Embedded
	@AttributeOverrides({ @AttributeOverride(name = "lat", column = @Column(name = "end_lat", precision = 9, scale = 6)),
			@AttributeOverride(name = "lng", column = @Column(name = "end_lng", precision = 9, scale = 6)),
			@AttributeOverride(name = "label", column = @Column(name = "end_label", length = 120)) })
	private GeoPoint end;

	@Column(name = "current_version_id")
	private UUID currentVersionId;

	/**
	 * Revisão mantida pelo BANCO (triggers em stop, parcel, delivery_event e route_version): muda a cada alteração nos
	 * filhos, ao contrário da versão JPA. Protege contra aplicar otimização obsoleta (CTO REVIEW 005, Missão 7).
	 */
	@Column(nullable = false, insertable = false, updatable = false)
	private long revision;

	@OneToMany(mappedBy = "route", cascade = CascadeType.ALL)
	private List<Stop> stops = new ArrayList<>();

	@Column(name = "archived_at")
	private Instant archivedAt;

	@Column(name = "created_at", nullable = false, updatable = false)
	private Instant createdAt;

	@Column(name = "updated_at", nullable = false)
	private Instant updatedAt;

	@Version
	private Long version;

	/** Chave da intenção de criar (CTO REVIEW 011-R1); null quando o cliente não enviou. */
	@Column(name = "idempotency_key", length = 100, updatable = false)
	private String idempotencyKey;

	/** Impressão do pedido de criação: a mesma chave com outro pedido é recusada. */
	@Column(name = "request_fingerprint", length = 64, updatable = false)
	private String requestFingerprint;

	protected Route() {
	}

	public static Route create(UUID id, UUID userId, Plan plan, Instant now) {
		return create(id, userId, plan, now, null, null);
	}

	public static Route create(UUID id, UUID userId, Plan plan, Instant now, String idempotencyKey,
			String requestFingerprint) {
		Route route = new Route();
		route.id = id;
		route.userId = userId;
		route.createdAt = now;
		route.idempotencyKey = idempotencyKey;
		route.requestFingerprint = requestFingerprint;
		route.replacePlan(plan, now);
		return route;
	}

	public String getRequestFingerprint() {
		return requestFingerprint;
	}

	public boolean isArchived() {
		return archivedAt != null;
	}

	public void replacePlan(Plan plan, Instant now) {
		InvalidInputException.check(plan.serviceDate() != null, "serviceDate", "Obrigatório.");
		InvalidInputException.check(plan.endMode() != null, "endMode", "Obrigatório.");
		InvalidInputException.check(plan.endMode() != EndMode.FIXED_END || plan.end() != null, "end",
				"Obrigatório quando endMode = FIXED_END.");
		InvalidInputException.check(plan.endMode() == EndMode.FIXED_END || plan.end() == null, "end",
				"Só com endMode = FIXED_END.");
		String cleanName = plan.name() == null || plan.name().isBlank()
				? "Rota " + plan.serviceDate().format(DEFAULT_NAME) : plan.name().strip();
		InvalidInputException.check(cleanName.length() <= 80, "name", "Até 80 caracteres.");
		InvalidInputException.check(cleanName.codePoints().noneMatch(Character::isISOControl), "name", "Caracteres inválidos.");
		this.serviceDate = plan.serviceDate();
		this.name = cleanName;
		this.vehicleId = plan.vehicleId();
		this.start = plan.start();
		this.endMode = plan.endMode();
		this.end = plan.end();
		this.updatedAt = now;
	}

	/**
	 * Cria paradas e encomendas a partir das linhas revisadas. Linhas com a mesma chave de parada (inclusive de
	 * paradas já existentes na rota) viram encomendas da mesma parada. Nada é descartado.
	 */
	public ImportResult addImportedParcels(List<ImportedParcel> lines, UUID batchId, int maxStops, Supplier<UUID> ids,
			Instant now) {
		return addImportedParcels(lines, batchId, maxStops, Double.MAX_VALUE, ids, now);
	}

	/**
	 * Como acima, mas uma linha só entra numa parada JÁ EXISTENTE com a mesma chave se os pontos forem compatíveis
	 * (ambos de imóvel, a até {@code mergeRadiusMeters}, mesma entrada). Senão vira parada própria, sem chave — nada é
	 * fundido em silêncio (CTO REVIEW 005, Missão 4).
	 */
	public ImportResult addImportedParcels(List<ImportedParcel> lines, UUID batchId, int maxStops,
			double mergeRadiusMeters, Supplier<UUID> ids, Instant now) {
		if (stops.size() + newStopsFor(lines) > maxStops) {
			throw new ConflictException(ROUTE_STOP_LIMIT);
		}
		Map<String, Stop> byKey = new HashMap<>();
		stops.stream().filter(s -> s.getStopKey() != null).forEach(s -> byKey.put(s.getStopKey(), s));
		List<UUID> created = new ArrayList<>();
		int merged = 0;
		HashSet<UUID> preExisting = new HashSet<>(stops.stream().map(Stop::getId).toList());
		for (ImportedParcel line : lines) {
			Stop stop = line.stopKey() == null ? null : byKey.get(line.stopKey());
			String key = line.stopKey();
			if (stop != null && preExisting.contains(stop.getId()) && !compatible(stop, line, mergeRadiusMeters)) {
				stop = null; // mesma chave de texto, mas outro lugar (ou sem prova): parada própria
				key = null;
			}
			if (stop == null) {
				Stop.GroupingBasis basis = key == null ? Stop.GroupingBasis.SINGLE : line.basis();
				stop = Stop.create(ids.get(), this, key, line.address(), line.location(), basis, now);
				stops.add(stop);
				created.add(stop.getId());
				if (key != null) {
					byKey.put(key, stop);
				}
			}
			else if (preExisting.contains(stop.getId())) {
				merged++;
			}
			stop.addParcel(ids.get(), line.externalId(), line.complement(), batchId, line.lineNo(), now);
		}
		updatedAt = now;
		return new ImportResult(created, created.size(), lines.size(), merged);
	}

	/** Sem localização dos dois lados (modo legado): o texto decide, como antes. */
	private static boolean compatible(Stop stop, ImportedParcel line, double radius) {
		var a = stop.location();
		var b = line.location();
		if (a.isEmpty() && b == null) {
			return true;
		}
		if (a.isEmpty() || b == null || !a.get().isBuilding() || !b.isBuilding()) {
			return false;
		}
		String ea = a.get().entrance() == null ? "" : a.get().entrance().strip().toUpperCase(java.util.Locale.ROOT);
		String eb = b.entrance() == null ? "" : b.entrance().strip().toUpperCase(java.util.Locale.ROOT);
		return a.get().metersTo(b) <= radius && ea.equals(eb);
	}

	/** Linhas cuja encomenda (id externo, sem diferenciar maiúsculas) já está em alguma parada da rota. */
	public List<Integer> linesWithParcelAlreadyInRoute(List<ImportedParcel> lines) {
		HashSet<String> existing = new HashSet<>();
		stops.forEach(s -> s.getParcels().stream().map(Parcel::getExternalId).filter(Objects::nonNull)
			.forEach(e -> existing.add(e.toUpperCase(java.util.Locale.ROOT))));
		return lines.stream()
			.filter(l -> l.externalId() != null && existing.contains(l.externalId().toUpperCase(java.util.Locale.ROOT)))
			.map(ImportedParcel::lineNo)
			.toList();
	}

	/** Quantas paradas novas estas linhas criariam (o resto junta em paradas existentes ou entre si). */
	public int newStopsFor(List<ImportedParcel> lines) {
		HashSet<String> existing = new HashSet<>();
		stops.stream().map(Stop::getStopKey).filter(Objects::nonNull).forEach(existing::add);
		return (int) lines.stream().filter(l -> l.stopKey() == null || existing.add(l.stopKey())).count();
	}

	/**
	 * Valida uma nova ordem manual contra a atual: mesmas paradas, sem repetição, posições travadas e paradas já
	 * visitadas no lugar. Devolve false se a ordem não mudou.
	 */
	public boolean checkReorder(List<UUID> current, List<UUID> requested) {
		InvalidInputException.check(requested != null && requested.size() == current.size()
				&& new HashSet<>(requested).size() == requested.size() && new HashSet<>(requested).equals(new HashSet<>(current)),
				"stopIds", "Envie todas as paradas da rota, cada uma uma vez.");
		for (Stop stop : stops) {
			int newPosition = requested.indexOf(stop.getId()) + 1;
			if (stop.getLockedPosition() != null && stop.getLockedPosition() != newPosition) {
				throw new ConflictException(LOCKED_POSITION_VIOLATED);
			}
			if (stop.isSettled() && newPosition != current.indexOf(stop.getId()) + 1) {
				throw new ConflictException(SETTLED_STOP_MOVED);
			}
		}
		return !requested.equals(current);
	}

	public void planStop(UUID stopId, StopPriority priority, boolean locked, java.time.LocalTime windowStart,
			java.time.LocalTime windowEnd, Integer serviceTimeS, String notes, List<UUID> currentSequence, Instant now) {
		Stop stop = stop(stopId).orElseThrow(() -> new NotFoundException("Stop"));
		Integer lockAt = locked ? currentSequence.indexOf(stopId) + 1 : null;
		stop.replacePlanning(priority, lockAt, windowStart, windowEnd, serviceTimeS, notes, now);
		updatedAt = now;
	}

	public void currentVersion(UUID versionId, Instant now) {
		this.currentVersionId = versionId;
		this.updatedAt = now;
	}

	public void archive(Instant now) {
		if (archivedAt == null) {
			archivedAt = now;
			updatedAt = now;
		}
	}

	public Status status() {
		List<Parcel> all = stops.stream().flatMap(s -> s.getParcels().stream()).toList();
		if (all.stream().allMatch(p -> p.getStatus() == ParcelStatus.PENDING)) {
			return Status.PLANNING;
		}
		return all.stream().anyMatch(p -> p.getStatus().isOpen()) ? Status.IN_PROGRESS : Status.COMPLETED;
	}

	/** Próxima parada a atender: a primeira da sequência ainda não visitada. */
	public Optional<UUID> nextStop(List<UUID> sequence) {
		return sequence.stream().filter(id -> stop(id).map(s -> !s.isSettled()).orElse(false)).findFirst();
	}

	public Optional<Stop> stop(UUID stopId) {
		return stops.stream().filter(s -> s.getId().equals(stopId)).findFirst();
	}

	public UUID getId() {
		return id;
	}

	public UUID getUserId() {
		return userId;
	}

	public LocalDate getServiceDate() {
		return serviceDate;
	}

	public String getName() {
		return name;
	}

	public UUID getVehicleId() {
		return vehicleId;
	}

	public GeoPoint getStart() {
		return start;
	}

	public EndMode getEndMode() {
		return endMode;
	}

	public GeoPoint getEnd() {
		return end;
	}

	public UUID getCurrentVersionId() {
		return currentVersionId;
	}

	public List<Stop> getStops() {
		return Collections.unmodifiableList(stops);
	}

	public Instant getCreatedAt() {
		return createdAt;
	}

	public Long getVersion() {
		return version;
	}

	public long getRevision() {
		return revision;
	}

}
