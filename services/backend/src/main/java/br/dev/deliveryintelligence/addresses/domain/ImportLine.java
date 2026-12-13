package br.dev.deliveryintelligence.addresses.domain;

import java.util.Arrays;
import java.util.EnumSet;
import java.util.Set;
import java.util.UUID;
import java.util.stream.Collectors;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.FetchType;
import jakarta.persistence.Id;
import jakarta.persistence.JoinColumn;
import jakarta.persistence.ManyToOne;
import jakarta.persistence.Table;

@Entity
@Table(name = "import_line")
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
		this.resolution = resolution;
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

}
