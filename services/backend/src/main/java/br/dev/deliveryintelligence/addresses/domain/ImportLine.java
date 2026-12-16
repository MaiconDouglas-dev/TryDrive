package br.dev.deliveryintelligence.addresses.domain;

import java.math.BigDecimal;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HexFormat;
import java.util.List;
import java.util.Optional;
import java.util.EnumSet;
import java.util.Set;
import java.util.UUID;
import java.util.stream.Collectors;

import jakarta.persistence.CollectionTable;
import jakarta.persistence.Column;
import jakarta.persistence.ElementCollection;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.FetchType;
import jakarta.persistence.Id;
import jakarta.persistence.JoinColumn;
import jakarta.persistence.ManyToOne;
import jakarta.persistence.OrderBy;
import jakarta.persistence.Table;

@Entity
@Table(name = "import_line")
@org.hibernate.annotations.DynamicUpdate // worker e usuário escrevem colunas diferentes da mesma linha
public class ImportLine {

	public enum Status {

		OK, WARNING, NEEDS_REVIEW, IGNORED

	}

	@Id
	private UUID id;

	@ManyToOne(fetch = FetchType.LAZY, optional = false)
	@JoinColumn(name = "batch_id", nullable = false, updatable = false)
	private ImportBatch batch;

	@Column(name = "user_id", nullable = false, updatable = false)
	private UUID userId;

	@Column(name = "line_no", nullable = false, updatable = false)
	private int lineNo;

	@Column(name = "raw_text", nullable = false, length = 300, updatable = false)
	private String rawText;

	@Column(name = "too_long", nullable = false, updatable = false)
	private boolean tooLong;

	@Column(length = 300)
	private String street;

	@Column(length = 30)
	private String number;

	@Column(length = 300)
	private String complement;

	@Column(length = 300)
	private String district;

	@Column(length = 300)
	private String city;

	@Column(length = 2)
	private String state;

	@Column(name = "postal_code", length = 8)
	private String postalCode;

	@Column(name = "parcel_id", length = 60)
	private String parcelId;

	@Column(length = 300)
	private String unparsed;

	@Column(name = "street_type_recognized", nullable = false)
	private boolean streetTypeRecognized;

	@Column(name = "invalid_postal_code", nullable = false)
	private boolean invalidPostalCode;

	@Column(nullable = false, columnDefinition = "varchar(30)[]")
	private String[] issues = new String[0];

	@Enumerated(EnumType.STRING)
	@Column(nullable = false, length = 10)
	private LineResolution resolution;

	@Column(name = "stop_group")
	private Integer stopGroup;

	@Column(nullable = false)
	private boolean standalone;

	@Column(name = "group_confirmed", nullable = false)
	private boolean groupConfirmed;

	// ---------- resolução geográfica (CTO REVIEW 005, Missão 2) ----------

	@Enumerated(EnumType.STRING)
	@Column(name = "geo_status", nullable = false, length = 20)
	private GeoStatus geoStatus = GeoStatus.PENDING;

	@Column(name = "geo_lat", precision = 9, scale = 6)
	private BigDecimal geoLat;

	@Column(name = "geo_lng", precision = 9, scale = 6)
	private BigDecimal geoLng;

	@Column(name = "geo_precision", length = 20)
	private String geoPrecision;

	@Column(name = "geo_confidence", precision = 4, scale = 3)
	private BigDecimal geoConfidence;

	@Enumerated(EnumType.STRING)
	@Column(name = "geo_source", length = 12)
	private GeoSource geoSource;

	@Column(name = "geo_reasons", nullable = false, columnDefinition = "varchar(40)[]")
	private String[] geoReasons = new String[0];

	@Column(name = "geo_provider", length = 40)
	private String geoProvider;

	@Column(name = "geo_dataset", length = 200)
	private String geoDataset;

	@Column(name = "geo_entrance", length = 200)
	private String geoEntrance;

	@Column(name = "geo_snap_m", precision = 9, scale = 1)
	private BigDecimal geoSnapM;

	@Column(name = "geo_input_key", length = 64)
	private String geoInputKey;

	@Column(name = "geo_attempts", nullable = false)
	private int geoAttempts;

	@Column(name = "geo_error", length = 30)
	private String geoError;

	@Column(name = "geo_claimed_at")
	private Instant geoClaimedAt;

	@Column(name = "geo_updated_at")
	private Instant geoUpdatedAt;

	// Carregados junto (uma subconsulta para o lote inteiro): a resposta é montada fora da transação.
	@ElementCollection(fetch = jakarta.persistence.FetchType.EAGER)
	@org.hibernate.annotations.Fetch(org.hibernate.annotations.FetchMode.SUBSELECT)
	@CollectionTable(name = "import_line_candidate", joinColumns = @JoinColumn(name = "line_id"))
	@OrderBy("rank")
	private List<LineCandidate> candidates = new ArrayList<>();

	protected ImportLine() {
	}

	static ImportLine parsed(UUID id, ImportBatch batch, int lineNo, String raw) {
		ImportLine line = new ImportLine();
		line.id = id;
		line.batch = batch;
		line.userId = batch.getUserId();
		line.lineNo = lineNo;
		line.tooLong = raw.length() > AddressParser.MAX_LINE_LENGTH;
		line.rawText = line.tooLong ? raw.substring(0, AddressParser.MAX_LINE_LENGTH) : raw;
		line.resolution = LineResolution.PENDING;
		line.apply(line.tooLong ? ParsedAddress.empty() : AddressParser.parse(raw));
		line.geoStatus = GeoStatus.PENDING;
		return line;
	}

	void apply(ParsedAddress a) {
		street = a.street();
		number = a.number();
		complement = a.complement();
		district = a.district();
		city = a.city();
		state = a.state();
		postalCode = a.postalCode();
		parcelId = a.parcelId();
		unparsed = a.unparsed();
		streetTypeRecognized = a.streetTypeRecognized();
		invalidPostalCode = a.invalidPostalCode();
	}

	void resolve(LineResolution resolution) {
		LineResolution before = this.resolution;
		this.resolution = resolution;
		if (resolution == LineResolution.IGNORED) {
			clearLocation(GeoStatus.IGNORED, null);
		}
		else if (before == LineResolution.IGNORED && geoStatus == GeoStatus.IGNORED) {
			clearLocation(GeoStatus.PENDING, null); // voltou a valer: geocodifica de novo
		}
	}

	// ---------- operações geográficas ----------

	/**
	 * Chave dos campos de endereço usados na geocodificação: se o endereço mudar depois, o resultado antigo não vale
	 * mais (CTO REVIEW 005: nunca manter coordenadas antigas num endereço corrigido).
	 */
	public String inputKey() {
		return inputKeyOf(street, number, complement, district, city, state, postalCode);
	}

	public static String inputKeyOf(String street, String number, String complement, String district, String city,
			String state, String postalCode) {
		String joined = String.join("|", AddressText.fold(street), AddressText.fold(number), AddressText.fold(complement),
				AddressText.fold(district), AddressText.fold(city), AddressText.fold(state),
				postalCode == null ? "" : postalCode);
		try {
			byte[] digest = MessageDigest.getInstance("SHA-256").digest(joined.getBytes(StandardCharsets.UTF_8));
			return HexFormat.of().formatHex(digest);
		}
		catch (java.security.NoSuchAlgorithmException e) {
			throw new IllegalStateException(e);
		}
	}

	/**
	 * Chave da memória privada: logradouro + número (com sufixo) + bairro + cidade + UF + CEP (CTO REVIEW 006,
	 * Missão 3). Antes era só logradouro + número + CEP (ou cidade): sem CEP juntava ruas homônimas de bairros
	 * diferentes e cidades homônimas de UFs diferentes. O complemento fica fora da chave (mesmo imóvel) e é
	 * comparado à parte ({@link #complementKeyOf}).
	 */
	public String addressKey() {
		return addressKeyOf(street, number, district, city, state, postalCode);
	}

	public static String addressKeyOf(String street, String number, String district, String city, String state,
			String postalCode) {
		return String.join("|", AddressText.streetKey(street), AddressText.numberKey(number), AddressText.fold(district),
				AddressText.fold(city), AddressText.fold(state), postalCode == null ? "" : postalCode);
	}

	/** Complemento normalizado (entrada, bloco, unidade) para comparar com o da memória. */
	public static String complementKeyOf(String complement) {
		return AddressText.fold(complement);
	}

	/** Complemento normalizado desta linha (para a memória privada). */
	public String complementKey() {
		return complementKeyOf(complement);
	}

	/** Endereço mudou: o resultado geográfico anterior caduca (candidatos, ponto, confirmação de grupo). */
	void addressChanged(Instant now) {
		groupConfirmed = false;
		clearLocation(resolution == LineResolution.IGNORED ? GeoStatus.IGNORED : GeoStatus.PENDING, now);
	}

	private void clearLocation(GeoStatus status, Instant now) {
		geoStatus = status;
		geoLat = null;
		geoLng = null;
		geoPrecision = null;
		geoConfidence = null;
		geoSource = null;
		geoReasons = new String[0];
		geoProvider = null;
		geoDataset = null;
		geoEntrance = null;
		geoSnapM = null;
		geoInputKey = null;
		geoAttempts = 0;
		geoError = null;
		geoClaimedAt = null;
		geoUpdatedAt = now;
		candidates.clear();
	}

	/** Resultado do geocodificador. Ignorado se o endereço mudou desde a reivindicação ({@code inputKey} diferente). */
	boolean recordGeocoding(String forInputKey, Instant claimedAt, GeoStatus status, List<LineCandidate> found, String provider,
			String dataset, Double snapM, List<String> reasons, Instant now) {
		if (!holdsClaim(forInputKey, claimedAt)) {
			return false;
		}
		clearLocation(status, now);
		candidates.addAll(found);
		geoProvider = provider;
		geoDataset = dataset;
		geoInputKey = forInputKey;
		geoReasons = reasons.toArray(String[]::new);
		if (status == GeoStatus.LOCATED && !found.isEmpty()) {
			LineCandidate best = found.get(0);
			point(best.getLat(), best.getLng(), best.getPrecision(), best.getConfidence(), GeoSource.GEOCODER);
			geoSnapM = GeoValues.meters(snapM);
		}
		return true;
	}

	/** Ponto vindo da memória privada do usuário. */
	boolean recordMemory(String forInputKey, Instant claimedAt, BigDecimal lat, BigDecimal lng, String entrance, Instant now) {
		if (!holdsClaim(forInputKey, claimedAt)) {
			return false;
		}
		clearLocation(GeoStatus.LOCATED, now);
		geoInputKey = forInputKey;
		point(lat, lng, "USER_MEMORY", null, GeoSource.MEMORY);
		geoEntrance = entrance;
		geoReasons = new String[] { "FROM_USER_MEMORY" };
		return true;
	}

	/**
	 * A reivindicação ainda é desta tentativa: linha em processamento, mesmo endereço e mesmo instante de reivindicação
	 * (fencing). Uma tentativa vencida e retomada por outro worker, ou reaberta pelo usuário, não grava mais nada.
	 */
	private boolean holdsClaim(String forInputKey, Instant claimedAt) {
		return geoStatus == GeoStatus.PROCESSING && inputKey().equals(forInputKey) && claimedAt != null
				&& claimedAt.equals(geoClaimedAt);
	}

	/**
	 * Base indisponível: volta para a fila com o código do erro (sem dado pessoal); na última tentativa vai para
	 * {@link GeoStatus#FAILED} (CTO REVIEW 006, Missão 2) em vez de ficar pendente para sempre.
	 */
	boolean retryLater(String forInputKey, Instant claimedAt, String errorCode, int maxAttempts, Instant now) {
		if (!holdsClaim(forInputKey, claimedAt)) {
			return false;
		}
		geoAttempts++;
		geoError = errorCode;
		geoUpdatedAt = now;
		if (geoAttempts >= maxAttempts) {
			geoStatus = GeoStatus.FAILED;
			geoClaimedAt = null;
		}
		else {
			geoStatus = GeoStatus.PENDING;
			geoClaimedAt = now; // espera {@code staleAfter} antes da próxima tentativa (sem laço apertado)
		}
		return true;
	}

	/**
	 * Nova tentativa pedida pelo usuário (base de volta): só para linha que falhou ou ainda espera nova tentativa.
	 * Zera as tentativas e a reivindicação, o que também invalida qualquer tentativa antiga em andamento.
	 */
	boolean reopenGeocoding(Instant now) {
		if (resolution == LineResolution.IGNORED || (geoStatus != GeoStatus.FAILED && geoStatus != GeoStatus.PENDING)) {
			return false;
		}
		geoStatus = GeoStatus.PENDING;
		geoAttempts = 0;
		geoError = null;
		geoClaimedAt = null;
		geoUpdatedAt = now;
		return true;
	}

	/** Escolha explícita de um candidato (ponto já validado quanto ao acesso viário por quem chama). */
	void selectCandidate(int rank, Double snapM, Instant now) {
		requireNotIgnored();
		LineCandidate c = candidate(rank).orElseThrow(() -> new br.dev.deliveryintelligence.platform.NotFoundException("Candidate"));
		List<LineCandidate> keep = List.copyOf(candidates);
		String provider = geoProvider;
		String dataset = geoDataset;
		String key = geoInputKey != null ? geoInputKey : inputKey();
		clearLocation(GeoStatus.LOCATED, now);
		candidates.addAll(keep);
		geoProvider = provider;
		geoDataset = dataset;
		geoInputKey = key;
		point(c.getLat(), c.getLng(), c.getPrecision(), c.getConfidence(), GeoSource.CANDIDATE);
		geoReasons = new String[] { "USER_SELECTED_CANDIDATE" };
		geoSnapM = GeoValues.meters(snapM);
	}

	/** Pino manual (cobertura e acesso viário validados por quem chama). */
	void pinManually(double lat, double lng, String entrance, Double snapM, Instant now) {
		requireNotIgnored();
		List<LineCandidate> keep = List.copyOf(candidates);
		clearLocation(GeoStatus.MANUAL, now);
		candidates.addAll(keep);
		geoInputKey = inputKey();
		point(GeoValues.coordinate(lat), GeoValues.coordinate(lng), "MANUAL", null, GeoSource.MANUAL);
		geoEntrance = entrance;
		geoSnapM = GeoValues.meters(snapM);
		geoReasons = new String[] { "USER_PIN" };
	}

	private void point(BigDecimal lat, BigDecimal lng, String precision, BigDecimal confidence, GeoSource source) {
		geoLat = lat;
		geoLng = lng;
		geoPrecision = precision;
		geoConfidence = confidence;
		geoSource = source;
	}

	private void requireNotIgnored() {
		if (resolution == LineResolution.IGNORED) {
			throw new br.dev.deliveryintelligence.platform.ConflictException("LINE_IGNORED");
		}
	}

	void confirmGroup(boolean confirmed) {
		this.groupConfirmed = confirmed;
	}

	public Optional<LineCandidate> candidate(int rank) {
		return candidates.stream().filter(c -> c.getRank() == rank).findFirst();
	}

	void analyzed(Set<AddressIssue> lineIssues, Integer group) {
		issues = lineIssues.stream().map(Enum::name).sorted().toArray(String[]::new);
		stopGroup = group;
	}

	public ParsedAddress address() {
		return new ParsedAddress(street, number, complement, district, city, state, postalCode, parcelId, unparsed,
				streetTypeRecognized, invalidPostalCode);
	}

	public Set<AddressIssue> getIssues() {
		return Arrays.stream(issues).map(AddressIssue::valueOf)
			.collect(Collectors.toCollection(() -> EnumSet.noneOf(AddressIssue.class)));
	}

	/**
	 * Impeditivos (BLOCKING, NEEDS_LOCATION) bloqueiam sempre — inclusive numa linha aceita antes do problema
	 * aparecer. Corrigíveis bloqueiam até o usuário aceitar. Avisos nunca bloqueiam.
	 */
	public Status status() {
		if (resolution == LineResolution.IGNORED) {
			return Status.IGNORED;
		}
		Set<AddressIssue> current = getIssues();
		if (current.stream().anyMatch(i -> !i.severity().acceptable())) {
			return Status.NEEDS_REVIEW;
		}
		boolean correctable = current.stream().anyMatch(i -> i.severity() == AddressIssue.Severity.CORRECTABLE);
		if (correctable && resolution != LineResolution.ACCEPTED) {
			return Status.NEEDS_REVIEW;
		}
		return current.isEmpty() ? Status.OK : Status.WARNING;
	}

	/** O texto original passou de 300 caracteres e foi guardado truncado (histórico preservado). */
	public boolean isRawTruncated() {
		return tooLong;
	}

	/** Linha longa só deixa de ser problema depois de corrigida à mão (o parser não a analisou). */
	boolean blocksAsTooLong() {
		return tooLong && resolution != LineResolution.FIXED;
	}

	public int getLineNo() {
		return lineNo;
	}

	public String getRawText() {
		return rawText;
	}

	/** O usuário pediu para esta linha não ser agrupada com outras na mesma parada. */
	public boolean isStandalone() {
		return standalone;
	}

	void standalone(boolean value) {
		this.standalone = value;
	}

	public LineResolution getResolution() {
		return resolution;
	}

	public Integer getStopGroup() {
		return stopGroup;
	}

	public java.util.UUID getId() {
		return id;
	}

	public java.util.UUID getUserId() {
		return userId;
	}

	public boolean isGroupConfirmed() {
		return groupConfirmed;
	}

	public GeoStatus getGeoStatus() {
		return geoStatus;
	}

	public BigDecimal getGeoLat() {
		return geoLat;
	}

	public BigDecimal getGeoLng() {
		return geoLng;
	}

	public String getGeoPrecision() {
		return geoPrecision;
	}

	public BigDecimal getGeoConfidence() {
		return geoConfidence;
	}

	public GeoSource getGeoSource() {
		return geoSource;
	}

	public List<String> getGeoReasons() {
		return List.of(geoReasons);
	}

	public String getGeoProvider() {
		return geoProvider;
	}

	public String getGeoDataset() {
		return geoDataset;
	}

	public String getGeoEntrance() {
		return geoEntrance;
	}

	public BigDecimal getGeoSnapM() {
		return geoSnapM;
	}

	public int getGeoAttempts() {
		return geoAttempts;
	}

	public String getGeoError() {
		return geoError;
	}

	public List<LineCandidate> getCandidates() {
		return java.util.Collections.unmodifiableList(candidates);
	}

	/** Precisão de imóvel (ou ponto confirmado pelo usuário): pode confirmar agrupamento geograficamente. */
	public boolean hasBuildingPrecision() {
		return geoStatus.resolved() && geoPrecision != null && switch (geoPrecision) {
			case "ROOFTOP", "MANUAL", "USER_MEMORY" -> true;
			default -> false;
		} && (geoSource != GeoSource.GEOCODER || geoConfidence != null);
	}

}
