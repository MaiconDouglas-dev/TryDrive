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
		requireOpen();
		ImportLine line = lines.stream().filter(l -> l.getLineNo() == lineNo).findFirst()
			.orElseThrow(() -> new br.dev.deliveryintelligence.platform.NotFoundException("Import line"));
		InvalidInputException.check(resolution != null, "resolution", "Obrigatório.");
		if (resolution == LineResolution.FIXED) {
			InvalidInputException.check(fixed != null, "fields", "Obrigatório para FIXED.");
			line.apply(fixed);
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
		line.resolve(resolution);
		updatedAt = now;
		analyze();
	}

	/** Marca o lote como usado pela rota. Exige revisão concluída e lote ainda não usado. */
	public List<ImportLine> commitTo(UUID routeId, Instant now) {
		requireOpen();
		if (!isReadyToCommit()) {
			throw new ConflictException(br.dev.deliveryintelligence.addresses.ImportCommits.IMPORT_NOT_READY);
		}
		committedRouteId = routeId;
		committedAt = now;
		updatedAt = now;
		return lines.stream().filter(l -> l.getResolution() != LineResolution.IGNORED).toList();
	}

	private void requireOpen() {
		if (committedRouteId != null) {
			throw new ConflictException(br.dev.deliveryintelligence.addresses.ImportCommits.IMPORT_ALREADY_COMMITTED);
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
		return lines.stream().noneMatch(l -> l.status() == ImportLine.Status.NEEDS_REVIEW);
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
