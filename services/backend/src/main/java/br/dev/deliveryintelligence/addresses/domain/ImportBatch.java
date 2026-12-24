package br.dev.deliveryintelligence.addresses.domain;

import java.time.Instant;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.UUID;
import java.util.function.Supplier;

import jakarta.persistence.CascadeType;
import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.OneToMany;
import jakarta.persistence.OrderBy;
import jakarta.persistence.Table;
import jakarta.persistence.Version;

import br.dev.deliveryintelligence.addresses.ImportCommits;
import br.dev.deliveryintelligence.platform.ConflictException;
import br.dev.deliveryintelligence.platform.InvalidInputException;

/**
 * Lote de importação (agregado): as linhas, seus problemas e a prévia de paradas. Toda mudança numa linha
 * reanalisa o lote, porque duplicidades e grupos dependem das outras linhas.
 */
@Entity
@Table(name = "import_batch")
public class ImportBatch {

	public static final int MAX_TEXT_LENGTH = 50_000;

	public static final int MAX_LINES = 500;

	public enum Source {

		PASTE

	}

	@Id
	private UUID id;

	@Column(name = "user_id", nullable = false, updatable = false)
	private UUID userId;

	@jakarta.persistence.Enumerated(jakarta.persistence.EnumType.STRING)
	@Column(nullable = false, length = 20, updatable = false)
	private Source source;

	@Column(name = "line_count", nullable = false, updatable = false)
	private int lineCount;

	@OneToMany(mappedBy = "batch", cascade = CascadeType.ALL, orphanRemoval = true)
	@OrderBy("lineNo")
	private List<ImportLine> lines = new ArrayList<>();

	/** Rota que recebeu as paradas deste lote; depois disso o lote é somente leitura. */
	@Column(name = "committed_route_id")
	private UUID committedRouteId;

	@Column(name = "committed_at")
	private Instant committedAt;

	/** Tentativa que ligou o lote (ADR-0011). Nulos em lote aberto ou confirmado antes da V19. */
	@Column(name = "commit_key", length = 100)
	private String commitKey;

	@Column(name = "commit_version")
	private Long commitVersion;

	@jakarta.persistence.Enumerated(jakarta.persistence.EnumType.STRING)
	@Column(name = "commit_policy", length = 10)
	private ImportCommits.DuplicatePolicy commitPolicy;

	@Column(name = "created_at", nullable = false, updatable = false)
	private Instant createdAt;

	@Column(name = "updated_at", nullable = false)
	private Instant updatedAt;

	@Version
	private Long version;

	protected ImportBatch() {
	}

	/** Uma linha não vazia = um endereço (RF-04.2). Linhas em branco não contam. */
	public static ImportBatch fromPastedText(UUID id, UUID userId, String text, Instant now, Supplier<UUID> ids) {
		InvalidInputException.check(text != null && !text.isBlank(), "text", "Cole pelo menos um endereço.");
		InvalidInputException.check(text.length() <= MAX_TEXT_LENGTH, "text",
				"Texto acima de " + MAX_TEXT_LENGTH + " caracteres.");
		List<String> rawLines = text.lines().map(String::strip).filter(l -> !l.isEmpty()).toList();
		InvalidInputException.check(rawLines.size() <= MAX_LINES, "text", "Máximo de " + MAX_LINES + " linhas.");

		ImportBatch batch = new ImportBatch();
		batch.id = id;
		batch.userId = userId;
		batch.source = Source.PASTE;
		batch.lineCount = rawLines.size();
		batch.createdAt = now;
		batch.updatedAt = now;
		for (int i = 0; i < rawLines.size(); i++) {
			batch.lines.add(ImportLine.parsed(ids.get(), batch, i + 1, rawLines.get(i)));
		}
		batch.analyze();
		return batch;
	}

	public static final String ISSUE_NOT_ACCEPTABLE = "ISSUE_NOT_ACCEPTABLE";

	/**
	 * Revisão de uma linha. {@code fixed} só vale (e é obrigatório) com {@link LineResolution#FIXED}. Aceitar é recusado
	 * se a linha tem problema impeditivo. {@code standalone} (opcional) tira a linha do agrupamento automático.
	 */
	public void resolveLine(int lineNo, LineResolution resolution, ParsedAddress fixed, Boolean standalone,
			Instant now) {
		resolveLine(lineNo, resolution, fixed, standalone, null, now);
	}

	/**
	 * Revisão de uma linha. {@code confirmGroup} (opcional) = o usuário confirma explicitamente que a linha pertence à
	 * parada sugerida pelo texto quando a geografia não basta (CTO REVIEW 005, Missão 4).
	 */
	public void resolveLine(int lineNo, LineResolution resolution, ParsedAddress fixed, Boolean standalone,
			Boolean confirmGroup, Instant now) {
		resolveLine(lineNo, resolution, fixed, null, standalone, confirmGroup, now);
	}

	/**
	 * Como acima, aceitando a correção como texto livre ({@code text}, só com FIXED): o servidor lê a linha com o mesmo
	 * leitor da colagem e os problemas são recalculados. Corrigir no mesmo lote evita um lote novo por correção (CTO
	 * REVIEW 011-R1, item 5). O texto original da linha continua guardado.
	 */
	public void resolveLine(int lineNo, LineResolution resolution, ParsedAddress fixed, String text,
			Boolean standalone, Boolean confirmGroup, Instant now) {
		requireOpen();
		if (text != null) {
			InvalidInputException.check(resolution == LineResolution.FIXED, "text", "Só aceito com FIXED.");
			InvalidInputException.check(fixed == null, "text", "Envie text ou fields, não os dois.");
			String clean = text.strip();
			InvalidInputException.check(!clean.isEmpty(), "text", "Obrigatório.");
			InvalidInputException.check(clean.length() <= AddressParser.MAX_LINE_LENGTH, "text",
					"Até " + AddressParser.MAX_LINE_LENGTH + " caracteres.");
			InvalidInputException.check(clean.indexOf('\n') < 0 && clean.indexOf('\r') < 0, "text", "Uma linha só.");
			fixed = AddressParser.parse(clean);
		}
		ImportLine line = lines.stream().filter(l -> l.getLineNo() == lineNo).findFirst()
			.orElseThrow(() -> new br.dev.deliveryintelligence.platform.NotFoundException("Import line"));
		InvalidInputException.check(resolution != null, "resolution", "Obrigatório.");
		if (resolution == LineResolution.FIXED) {
			InvalidInputException.check(fixed != null, "fields", "Obrigatório para FIXED.");
			String before = line.inputKey();
			line.apply(fixed);
			if (!before.equals(line.inputKey())) {
				line.addressChanged(now); // coordenadas antigas nunca ficam num endereço corrigido
			}
		}
		else {
			InvalidInputException.check(fixed == null, "fields", "Só aceito com FIXED.");
		}
		if (resolution == LineResolution.ACCEPTED
				&& line.getIssues().stream().anyMatch(i -> !i.severity().acceptable())) {
			throw new ConflictException(ISSUE_NOT_ACCEPTABLE);
		}
		if (standalone != null) {
			line.standalone(standalone);
		}
		if (confirmGroup != null) {
			line.confirmGroup(confirmGroup);
		}
		line.resolve(resolution);
		updatedAt = now;
		analyze();
	}

	// ---------- resolução geográfica (CTO REVIEW 005) ----------

	public static final String LOCATION_PENDING = "LOCATION_PENDING";

	public static final String GROUP_NOT_CONFIRMED = "GROUP_NOT_CONFIRMED";

	/** Nenhuma linha ativa: todas foram tiradas da rota (CTO REVIEW 012, A2). Lote vazio nunca vira paradas. */
	public static final String NO_ACTIVE_LINES = "NO_ACTIVE_LINES";

	public ImportLine line(int lineNo) {
		return lines.stream().filter(l -> l.getLineNo() == lineNo).findFirst()
			.orElseThrow(() -> new br.dev.deliveryintelligence.platform.NotFoundException("Import line"));
	}

	public java.util.Optional<ImportLine> lineById(UUID lineId) {
		return lines.stream().filter(l -> l.getId().equals(lineId)).findFirst();
	}

	/** Resultado do worker. Não muda {@code updatedAt}/versão do lote: não disputa com a revisão do usuário. */
	public boolean recordGeocoding(UUID lineId, String inputKey, Instant claimedAt, GeoStatus status,
			List<LineCandidate> candidates, String provider, String dataset, Double snapM, List<String> reasons,
			Instant now) {
		return committedRouteId == null && lineById(lineId)
			.map(l -> l.recordGeocoding(inputKey, claimedAt, status, candidates, provider, dataset, snapM, reasons, now))
			.orElse(false);
	}

	public boolean recordMemory(UUID lineId, String inputKey, Instant claimedAt, java.math.BigDecimal lat,
			java.math.BigDecimal lng, String entrance, Instant now) {
		return committedRouteId == null && lineById(lineId)
			.map(l -> l.recordMemory(inputKey, claimedAt, lat, lng, entrance, now)).orElse(false);
	}

	public boolean retryGeocodingLater(UUID lineId, String inputKey, Instant claimedAt, String errorCode,
			int maxAttempts, Instant now) {
		return lineById(lineId).map(l -> l.retryLater(inputKey, claimedAt, errorCode, maxAttempts, now)).orElse(false);
	}

	/** Reabre a geocodificação das linhas que falharam (pedido explícito do usuário). Devolve quantas reabriu. */
	public int reopenFailedGeocoding(Instant now) {
		requireOpen();
		int n = 0;
		for (ImportLine l : lines) {
			if (l.reopenGeocoding(now)) {
				n++;
			}
		}
		if (n > 0) {
			updatedAt = now;
		}
		return n;
	}

	public void selectCandidate(int lineNo, int rank, Double snapM, Instant now) {
		requireOpen();
		line(lineNo).selectCandidate(rank, snapM, now);
		updatedAt = now;
	}

	public void pinManually(int lineNo, double lat, double lng, String entrance, Double snapM, Instant now) {
		requireOpen();
		InvalidInputException.check(entrance == null || entrance.length() <= 200, "entrance", "Até 200 caracteres.");
		InvalidInputException.check(entrance == null || entrance.codePoints().noneMatch(Character::isISOControl),
				"entrance", "Caracteres inválidos.");
		line(lineNo).pinManually(lat, lng, entrance == null || entrance.isBlank() ? null : entrance.strip(), snapM, now);
		updatedAt = now;
	}

	/** Regras de confirmação geográfica de agrupamento. */
	public record GroupRules(double radiusMeters, double minConfidence) {
	}

	public enum GroupBasis {

		/** Uma linha só. */
		SINGLE,
		/** Mesmo texto e confirmado pela geografia (pontos de imóvel próximos, confiança suficiente, mesma entrada). */
		GEO_CONFIRMED,
		/** Mesmo texto e confirmado explicitamente pelo usuário em todas as linhas. */
		USER_CONFIRMED,
		/** Mesmo texto, mas a geografia não confirma: exige decisão (confirmar ou separar). */
		NEEDS_CONFIRMATION,
		/** Mesmo texto, sem exigência de localização (modo legado): indicação preliminar. */
		TEXTUAL_KEY

	}

	/** Grupo (parada prevista) e por que as linhas estão juntas. */
	public record Group(int stopGroup, List<ImportLine> lines, GroupBasis basis, Double maxDistanceMeters) {
	}

	/**
	 * Proximidade sozinha não junta nada: o grupo nasce do texto (mesmo logradouro + número + CEP/cidade) e só é
	 * confirmado pela geografia se TODAS as linhas têm ponto de imóvel, confiança suficiente, mesma entrada e estão a
	 * até {@code radiusMeters} umas das outras. Senão o usuário confirma ou separa.
	 */
	public List<Group> groups(GroupRules rules, boolean requireLocation) {
		java.util.Map<Integer, List<ImportLine>> byGroup = new java.util.TreeMap<>();
		lines.stream().filter(l -> l.getStopGroup() != null && l.getResolution() != LineResolution.IGNORED)
			.forEach(l -> byGroup.computeIfAbsent(l.getStopGroup(), g -> new ArrayList<>()).add(l));
		List<Group> out = new ArrayList<>();
		byGroup.forEach((g, members) -> {
			if (members.size() == 1) {
				out.add(new Group(g, members, GroupBasis.SINGLE, null));
				return;
			}
			if (!requireLocation) {
				out.add(new Group(g, members, GroupBasis.TEXTUAL_KEY, null));
				return;
			}
			Double max = maxDistance(members);
			boolean geo = max != null && max <= rules.radiusMeters()
					&& members.stream().allMatch(l -> l.hasBuildingPrecision() && (l.getGeoConfidence() == null
							|| l.getGeoConfidence().doubleValue() >= rules.minConfidence()))
					&& members.stream().map(l -> AddressText.fold(l.getGeoEntrance())).distinct().count() == 1;
			GroupBasis basis = geo ? GroupBasis.GEO_CONFIRMED
					: members.stream().allMatch(ImportLine::isGroupConfirmed) ? GroupBasis.USER_CONFIRMED
							: GroupBasis.NEEDS_CONFIRMATION;
			out.add(new Group(g, members, basis, max));
		});
		return out;
	}

	private static Double maxDistance(List<ImportLine> members) {
		if (members.stream().anyMatch(l -> l.getGeoLat() == null)) {
			return null;
		}
		double max = 0;
		for (int i = 0; i < members.size(); i++) {
			for (int j = i + 1; j < members.size(); j++) {
				max = Math.max(max, GeoValues.meters(members.get(i).getGeoLat(), members.get(i).getGeoLng(),
						members.get(j).getGeoLat(), members.get(j).getGeoLng()));
			}
		}
		return Math.round(max * 10) / 10.0;
	}

	/** O que ainda impede virar paradas (vazio = pronto). Códigos estáveis, sem dado pessoal. */
	public List<String> blockers(GroupRules rules, boolean requireLocation) {
		List<String> out = new ArrayList<>();
		if (!hasActiveLines()) {
			out.add(NO_ACTIVE_LINES);
		}
		if (lines.stream().anyMatch(l -> l.status() == ImportLine.Status.NEEDS_REVIEW)) {
			out.add(ImportCommits.IMPORT_NOT_READY);
		}
		if (requireLocation) {
			if (lines.stream().anyMatch(l -> l.getResolution() != LineResolution.IGNORED && !l.getGeoStatus().resolved())) {
				out.add(LOCATION_PENDING);
			}
			if (groups(rules, true).stream().anyMatch(g -> g.basis() == GroupBasis.NEEDS_CONFIRMATION)) {
				out.add(GROUP_NOT_CONFIRMED);
			}
		}
		return out;
	}

	/**
	 * Marca o lote como usado pela rota e guarda a tentativa (ADR-0011). Só vale para a versão que a pessoa revisou: o
	 * lote aberto em outra versão é recusado, mesmo pronto. Exige localização e grupos confirmados quando configurado.
	 */
	public List<ImportLine> commitTo(ImportCommits.CommitIntent intent, Instant now, GroupRules rules,
			boolean requireLocation) {
		requireSameIntentForKey(intent);
		requireOpen();
		ConflictException.requireVersion(intent.reviewedVersion(), version);
		List<String> blockers = blockers(rules, requireLocation);
		if (!blockers.isEmpty()) {
			throw new ConflictException(ImportCommits.IMPORT_NOT_READY, java.util.Map.of("blockers", blockers));
		}
		committedRouteId = intent.routeId();
		committedAt = now;
		commitKey = intent.key();
		commitVersion = intent.reviewedVersion();
		commitPolicy = intent.policy();
		updatedAt = now;
		return lines.stream().filter(l -> l.getResolution() != LineResolution.IGNORED).toList();
	}

	/** De quem é a confirmação gravada, do ponto de vista de quem pergunta. */
	public enum CommitAttribution {

		/** A tentativa informada foi a que ligou o lote. */
		OWN,
		/** Foi outra tentativa (outro aparelho, por exemplo). A chave dela nunca é exposta. */
		OTHER,
		/** Confirmado antes de o lote guardar a tentativa. */
		UNKNOWN

	}

	/** Lote usado: a tentativa é a vencedora? Mesma chave com outra intenção: 409 {@code IDEMPOTENCY_KEY_REUSED}. */
	public CommitAttribution attributionOf(ImportCommits.CommitIntent intent) {
		requireSameIntentForKey(intent);
		return commitKey == null ? CommitAttribution.UNKNOWN
				: commitKey.equals(intent.key()) ? CommitAttribution.OWN : CommitAttribution.OTHER;
	}

	private void requireSameIntentForKey(ImportCommits.CommitIntent intent) {
		if (committedRouteId != null && intent.key().equals(commitKey)
				&& !(committedRouteId.equals(intent.routeId()) && commitVersion == intent.reviewedVersion()
						&& commitPolicy == intent.policy())) {
			throw new ConflictException(ImportCommits.IDEMPOTENCY_KEY_REUSED);
		}
	}

	private void requireOpen() {
		if (committedRouteId != null) {
			throw new ConflictException(ImportCommits.IMPORT_ALREADY_COMMITTED);
		}
	}

	public UUID getCommittedRouteId() {
		return committedRouteId;
	}

	private void analyze() {
		var input = lines.stream().map(l -> new BatchAnalysis.Line(l.getLineNo(), l.address(),
				l.getResolution() == LineResolution.IGNORED, l.blocksAsTooLong(), l.isStandalone())).toList();
		BatchAnalysis.Result result = BatchAnalysis.analyze(input);
		for (ImportLine line : lines) {
			line.analyzed(result.issues().get(line.getLineNo()), result.groupOfLine().get(line.getLineNo()));
		}
	}

	/** Pronto para virar paradas quando nenhuma linha precisa de revisão. */
	public boolean isReadyToCommit() {
		return hasActiveLines() && lines.stream().noneMatch(l -> l.status() == ImportLine.Status.NEEDS_REVIEW);
	}

	/** Há ao menos uma linha que vira encomenda. */
	public boolean hasActiveLines() {
		return lines.stream().anyMatch(l -> l.getResolution() != LineResolution.IGNORED);
	}

	public UUID getId() {
		return id;
	}

	public UUID getUserId() {
		return userId;
	}

	public Source getSource() {
		return source;
	}

	public List<ImportLine> getLines() {
		return Collections.unmodifiableList(lines);
	}

	public Instant getCreatedAt() {
		return createdAt;
	}

	public Long getVersion() {
		return version;
	}

}
