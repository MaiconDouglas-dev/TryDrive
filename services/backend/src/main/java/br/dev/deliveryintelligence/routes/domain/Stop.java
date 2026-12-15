package br.dev.deliveryintelligence.routes.domain;

import java.time.Instant;
import java.time.LocalTime;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.UUID;

import jakarta.persistence.CascadeType;
import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.FetchType;
import jakarta.persistence.Id;
import jakarta.persistence.JoinColumn;
import jakarta.persistence.ManyToOne;
import jakarta.persistence.OneToMany;
import jakarta.persistence.OrderBy;
import jakarta.persistence.Table;
import jakarta.persistence.Version;

import org.hibernate.annotations.BatchSize;

import br.dev.deliveryintelligence.platform.InvalidInputException;

/** Visita a um local numa rota. Contém N encomendas; o status é derivado delas. */
@Entity
@Table(name = "stop")
public class Stop {

	public enum Status {

		/** Nenhuma encomenda saiu de PENDING. */
		PENDING,
		/** Alguma encomenda a caminho ou no local. */
		ACTIVE,
		/** Parte resolvida, parte ainda pendente ou frustrada. */
		PARTIAL,
		/** Todas entregues ou canceladas. */
		COMPLETED

	}

	public static final int MAX_SERVICE_TIME_S = 3600;

	/**
	 * Por que estas encomendas estão juntas. {@code TEXTUAL_KEY}: mesmo texto normalizado (indicação preliminar, sem
	 * confirmação geográfica); {@code SINGLE}: parada de uma linha só. A geocodificação (2.4) acrescenta confirmação.
	 */
	public enum GroupingBasis {

		TEXTUAL_KEY, SINGLE,
		/** Mesmo texto e confirmado pela geografia (ciclo 2.5). */
		GEO_CONFIRMED,
		/** Mesmo texto e confirmado explicitamente pelo usuário. */
		USER_CONFIRMED

	}

	@Id
	private UUID id;

	@ManyToOne(fetch = FetchType.LAZY, optional = false)
	@JoinColumn(name = "route_id", nullable = false, updatable = false)
	private Route route;

	@Column(name = "user_id", nullable = false, updatable = false)
	private UUID userId;

	/** Chave de agrupamento da importação; permite juntar encomendas de importações posteriores. */
	@Column(name = "stop_key", length = 400, updatable = false)
	private String stopKey;

	@Column(length = 300, updatable = false)
	private String street;

	@Column(length = 30, updatable = false)
	private String number;

	@Column(length = 300, updatable = false)
	private String district;

	@Column(length = 300, updatable = false)
	private String city;

	@Column(length = 2, updatable = false)
	private String state;

	@Column(name = "postal_code", length = 8, updatable = false)
	private String postalCode;

	@Enumerated(EnumType.STRING)
	@Column(name = "grouping_basis", nullable = false, length = 20, updatable = false)
	private GroupingBasis groupingBasis;

	/** Ponto da parada (da resolução geográfica da importação). Nulo só no modo sem localização obrigatória. */
	@Column(precision = 9, scale = 6)
	private java.math.BigDecimal lat;

	@Column(precision = 9, scale = 6)
	private java.math.BigDecimal lng;

	@Column(name = "geo_precision", length = 20)
	private String geoPrecision;

	@Column(name = "geo_source", length = 12)
	private String geoSource;

	@Column(length = 200)
	private String entrance;

	@Enumerated(EnumType.STRING)
	@Column(nullable = false, length = 10)
	private StopPriority priority;

	/** Posição (1..n) em que a parada está travada; o otimizador e a ordem manual precisam respeitá-la. */
	@Column(name = "locked_position")
	private Integer lockedPosition;

	@Column(name = "window_start")
	private LocalTime windowStart;

	@Column(name = "window_end")
	private LocalTime windowEnd;

	/** Null = padrão do perfil do usuário. */
	@Column(name = "service_time_s")
	private Integer serviceTimeS;

	@Column(length = 500)
	private String notes;

	@OneToMany(mappedBy = "stop", cascade = CascadeType.ALL)
	@OrderBy("createdAt, id")
	@BatchSize(size = 100)
	private List<Parcel> parcels = new ArrayList<>();

	@Column(name = "created_at", nullable = false, updatable = false)
	private Instant createdAt;

	@Column(name = "updated_at", nullable = false)
	private Instant updatedAt;

	@Version
	private Long version;

	protected Stop() {
	}

	static Stop create(UUID id, Route route, String stopKey, StopAddress address, Instant now) {
		return create(id, route, stopKey, address, null,
				stopKey == null ? GroupingBasis.SINGLE : GroupingBasis.TEXTUAL_KEY, now);
	}

	static Stop create(UUID id, Route route, String stopKey, StopAddress address, StopLocation location,
			GroupingBasis basis, Instant now) {
		Stop s = create0(id, route, stopKey, address, now);
		s.groupingBasis = basis;
		if (location != null) {
			s.lat = location.lat();
			s.lng = location.lng();
			s.geoPrecision = location.precision();
			s.geoSource = location.source();
			s.entrance = location.entrance();
		}
		return s;
	}

	private static Stop create0(UUID id, Route route, String stopKey, StopAddress address, Instant now) {
		Stop s = new Stop();
		s.id = id;
		s.route = route;
		s.userId = route.getUserId();
		s.stopKey = stopKey;
		s.street = address.street();
		s.number = address.number();
		s.district = address.district();
		s.city = address.city();
		s.state = address.state();
		s.postalCode = address.postalCode();
		s.priority = StopPriority.NORMAL;
		s.groupingBasis = stopKey == null ? GroupingBasis.SINGLE : GroupingBasis.TEXTUAL_KEY;
		s.createdAt = now;
		s.updatedAt = now;
		return s;
	}

	Parcel addParcel(UUID parcelId, String externalId, String complement, UUID batchId, Integer lineNo, Instant now) {
		Parcel parcel = Parcel.create(parcelId, this, externalId, complement, batchId, lineNo, now);
		parcels.add(parcel);
		updatedAt = now;
		return parcel;
	}

	/** Atributos de planejamento (US-504), semântica de PUT. {@code lockAt} = posição atual ou null para destravar. */
	void replacePlanning(StopPriority priority, Integer lockAt, LocalTime windowStart, LocalTime windowEnd,
			Integer serviceTimeS, String notes, Instant now) {
		InvalidInputException.check(priority != null, "priority", "Obrigatório.");
		InvalidInputException.check((windowStart == null) == (windowEnd == null), "window",
				"Informe início e fim da janela, ou nenhum.");
		InvalidInputException.check(windowStart == null || windowStart.isBefore(windowEnd), "window",
				"Início precisa ser antes do fim.");
		InvalidInputException.check(serviceTimeS == null || (serviceTimeS >= 0 && serviceTimeS <= MAX_SERVICE_TIME_S),
				"serviceTimeS", "Entre 0 e 3600 segundos.");
		String cleanNotes = notes == null || notes.isBlank() ? null : notes.strip();
		InvalidInputException.check(cleanNotes == null || cleanNotes.length() <= 500, "notes", "Até 500 caracteres.");
		InvalidInputException.check(cleanNotes == null || cleanNotes.codePoints()
			.noneMatch(c -> Character.isISOControl(c) && c != '\n'), "notes", "Caracteres inválidos.");
		this.priority = priority;
		this.lockedPosition = lockAt;
		this.windowStart = windowStart;
		this.windowEnd = windowEnd;
		this.serviceTimeS = serviceTimeS;
		this.notes = cleanNotes;
		this.updatedAt = now;
	}

	public Status status() {
		if (parcels.isEmpty() || parcels.stream().allMatch(p -> p.getStatus() == ParcelStatus.PENDING)) {
			return Status.PENDING;
		}
		if (parcels.stream().allMatch(p -> p.getStatus() == ParcelStatus.DELIVERED || p.getStatus() == ParcelStatus.CANCELLED)) {
			return Status.COMPLETED;
		}
		if (parcels.stream().anyMatch(p -> p.getStatus() == ParcelStatus.EN_ROUTE || p.getStatus() == ParcelStatus.AT_STOP)) {
			return Status.ACTIVE;
		}
		return Status.PARTIAL;
	}

	/** Já visitada: nenhuma encomenda precisa mais ir até lá. Paradas assim não mudam de posição. */
	public boolean isSettled() {
		return !parcels.isEmpty() && parcels.stream().noneMatch(p -> p.getStatus().isOpen());
	}

	public UUID getId() {
		return id;
	}

	public Route getRoute() {
		return route;
	}

	public String getStopKey() {
		return stopKey;
	}

	public StopAddress address() {
		return new StopAddress(street, number, district, city, state, postalCode);
	}

	public GroupingBasis getGroupingBasis() {
		return groupingBasis;
	}

	/** Ponto da parada, se resolvido. */
	public java.util.Optional<StopLocation> location() {
		return lat == null ? java.util.Optional.empty()
				: java.util.Optional.of(new StopLocation(lat, lng, geoPrecision, geoSource, entrance));
	}

	public StopPriority getPriority() {
		return priority;
	}

	public Integer getLockedPosition() {
		return lockedPosition;
	}

	public LocalTime getWindowStart() {
		return windowStart;
	}

	public LocalTime getWindowEnd() {
		return windowEnd;
	}

	public Integer getServiceTimeS() {
		return serviceTimeS;
	}

	public String getNotes() {
		return notes;
	}

	public List<Parcel> getParcels() {
		return Collections.unmodifiableList(parcels);
	}

	public Long getVersion() {
		return version;
	}

}
