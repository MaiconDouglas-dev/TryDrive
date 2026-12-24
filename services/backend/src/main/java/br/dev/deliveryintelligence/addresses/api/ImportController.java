package br.dev.deliveryintelligence.addresses.api;

import io.swagger.v3.oas.annotations.Parameter;
import io.swagger.v3.oas.annotations.media.Schema;
import io.swagger.v3.oas.annotations.headers.Header;
import io.swagger.v3.oas.annotations.responses.ApiResponse;
import java.net.URI;
import java.time.Instant;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.stream.Collectors;

import org.springframework.http.HttpStatus;
import org.springframework.http.ProblemDetail;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import br.dev.deliveryintelligence.addresses.ImportCommits;
import br.dev.deliveryintelligence.addresses.application.ImportCommitRecovery;
import br.dev.deliveryintelligence.addresses.application.ImportService;
import br.dev.deliveryintelligence.addresses.domain.AddressIssue;
import br.dev.deliveryintelligence.addresses.domain.FixedAddress;
import br.dev.deliveryintelligence.addresses.domain.ImportBatch;
import br.dev.deliveryintelligence.addresses.domain.ImportLine;
import br.dev.deliveryintelligence.addresses.domain.LineResolution;
import br.dev.deliveryintelligence.addresses.domain.ParsedAddress;
import br.dev.deliveryintelligence.platform.CurrentUser;
import br.dev.deliveryintelligence.platform.IdempotencyKeys;
import br.dev.deliveryintelligence.platform.InvalidInputException;

/**
 * Importação de endereços. A ligação com uma rota (e a criação das paradas) acontece no ciclo 5; aqui o lote é
 * revisado e mostra quantas paradas vai gerar.
 */
@RestController
@RequestMapping("/api/v1/imports")
class ImportController {

	private final ImportService service;

	private final br.dev.deliveryintelligence.addresses.ImportGeocoding geocoding;

	private final ImportCommitRecovery recovery;

	ImportController(ImportService service, br.dev.deliveryintelligence.addresses.ImportGeocoding geocoding,
			ImportCommitRecovery recovery) {
		this.recovery = recovery;
		this.service = service;
		this.geocoding = geocoding;
	}

	@PostMapping
	@ApiResponse(responseCode = "201", description = "Lote criado.", headers = @Header(name = "Location", description = "URL do recurso criado.", schema = @Schema(type = "string", format = "uri")))
	ResponseEntity<BatchResponse> create(CurrentUser user, @RequestBody CreateRequest request) {
		InvalidInputException.check("PASTE".equals(request.source()), "source", "Use PASTE.");
		ImportBatch batch = service.importPastedText(user.id(), request.text());
		return ResponseEntity.created(URI.create("/api/v1/imports/" + batch.getId()))
			.body(BatchResponse.from(batch, service.locationSettings()));
	}

	@GetMapping("/{id}")
	BatchResponse get(CurrentUser user, @PathVariable UUID id) {
		return BatchResponse.from(service.get(user.id(), id), service.locationSettings());
	}

	/**
	 * Nova tentativa de geocodificação para as linhas que falharam ({@code FAILED}) ou ainda esperam (CTO REVIEW 006,
	 * Missão 2). O worker volta a processá-las; o lote é devolvido com as linhas em {@code PENDING}.
	 */
	@PostMapping("/{id}/geocoding/retry")
	BatchResponse retryGeocoding(CurrentUser user, @PathVariable UUID id) {
		geocoding.retryFailed(user.id(), id);
		return get(user, id);
	}

	@PutMapping("/{id}/lines/{lineNo}")
	BatchResponse resolve(CurrentUser user, @PathVariable UUID id, @PathVariable int lineNo,
			@RequestBody ResolveRequest request) {
		ParsedAddress fixed = request.fields() == null ? null : request.fields().toParsed();
		return BatchResponse.from(service.resolveLine(user.id(), id, lineNo, request.resolution(), fixed,
				request.text(), request.standalone(), request.confirmGroup(), request.version()),
				service.locationSettings());
	}

	/**
	 * Resolve uma confirmação cuja resposta se perdeu (ADR-0011), com os mesmos dados dela. {@code NOT_APPLIED} encerra a
	 * versão informada: nenhuma confirmação dela grava depois, de nenhum aparelho. Repetir é seguro. O {@code GET} do lote
	 * não serve para isso: ele pode mostrar o lote aberto enquanto a confirmação ainda grava.
	 */
	@PostMapping("/{id}/commit-recovery")
	RecoveryResponse recoverCommit(CurrentUser user, @PathVariable UUID id, @RequestBody RecoveryRequest request,
			@Parameter(required = true) @RequestHeader(name = "Idempotency-Key", required = false) String idempotencyKey) {
		return RecoveryResponse.from(recovery.recover(user.id(), id, request.toIntent(idempotencyKey)),
				service.locationSettings());
	}

	/** 503 só desta operação: a trava não veio no limite e nada mudou. Os outros 503 seguem o tratamento global. */
	@ExceptionHandler(ImportCommitRecovery.CommitStatusUnknownException.class)
	ResponseEntity<ProblemDetail> commitStatusUnknown() {
		ProblemDetail problem = ProblemDetail.forStatusAndDetail(HttpStatus.SERVICE_UNAVAILABLE,
				"Ainda não dá para saber o resultado da confirmação.");
		problem.setProperty("code", "COMMIT_STATUS_UNKNOWN");
		return ResponseEntity.status(HttpStatus.SERVICE_UNAVAILABLE).header("Retry-After", "2").body(problem);
	}

	/** Os mesmos dados da confirmação em dúvida: rota pedida, versão revisada e política efetiva. */
	record RecoveryRequest(@Schema(requiredMode = Schema.RequiredMode.REQUIRED) UUID routeId,
			@Schema(requiredMode = Schema.RequiredMode.REQUIRED) Long version,
			@Schema(requiredMode = Schema.RequiredMode.REQUIRED) ImportCommits.DuplicatePolicy onDuplicateParcel) {

		ImportCommits.CommitIntent toIntent(String idempotencyKey) {
			InvalidInputException.check(routeId != null, "routeId", "Obrigatório.");
			InvalidInputException.check(version != null && version >= 0, "version", "Obrigatório: a versão revisada.");
			InvalidInputException.check(onDuplicateParcel != null, "onDuplicateParcel", "Obrigatório.");
			return new ImportCommits.CommitIntent(routeId, version, onDuplicateParcel,
					IdempotencyKeys.require(idempotencyKey));
		}
	}

	/** {@code committedRouteId} e {@code attempt} só com {@code COMMITTED}. {@code batch}: estado atual do lote. */
	record RecoveryResponse(ImportCommitRecovery.Outcome outcome, UUID committedRouteId,
			ImportBatch.CommitAttribution attempt, BatchResponse batch) {

		static RecoveryResponse from(ImportCommitRecovery.Recovery r,
				br.dev.deliveryintelligence.addresses.infra.ImportProperties.Location settings) {
			return new RecoveryResponse(r.outcome(), r.batch().getCommittedRouteId(), r.attribution(),
					BatchResponse.from(r.batch(), settings));
		}
	}

	record CreateRequest(String source, String text) {

		@Override
		public String toString() {
			return "CreateRequest[***]";
		}
	}

	/**
	 * {@code confirmGroup}: o usuário confirma que a linha é da parada sugerida pelo texto (CTO REVIEW 005).
	 * {@code text}: correção da linha como texto livre, com FIXED, no lugar de {@code fields} (CTO REVIEW 011-R1).
	 */
	record ResolveRequest(LineResolution resolution, Fields fields, Boolean standalone, Boolean confirmGroup,
			Long version, String text) {

		@Override
		public String toString() {
			return "ResolveRequest[" + resolution + ", ***]";
		}
	}

	record Fields(String street, String number, String complement, String district, String city, String state,
			String postalCode, String parcelId) {

		ParsedAddress toParsed() {
			return FixedAddress.of(street, number, complement, district, city, state, postalCode, parcelId);
		}

		static Fields from(ParsedAddress a) {
			return new Fields(a.street(), a.number(), a.complement(), a.district(), a.city(), a.state(),
					a.postalCode(), a.parcelId());
		}

		@Override
		public String toString() {
			return "Fields[***]";
		}
	}

	record Issue(AddressIssue code, AddressIssue.Severity severity, boolean acceptable) {
	}

	/** Ponto escolhido para a linha (null enquanto não resolvida). */
	record Location(java.math.BigDecimal lat, java.math.BigDecimal lng, String precision, java.math.BigDecimal confidence,
			br.dev.deliveryintelligence.addresses.domain.GeoSource source, String entrance, java.math.BigDecimal snapM) {
	}

	record CandidateView(int rank, java.math.BigDecimal lat, java.math.BigDecimal lng, String precision,
			java.math.BigDecimal confidence, String matchedStreet, Integer matchedNumber, String postalCode,
			String locality, List<String> reasons, String provider) {

		static CandidateView from(br.dev.deliveryintelligence.addresses.domain.LineCandidate c) {
			return new CandidateView(c.getRank(), c.getLat(), c.getLng(), c.getPrecision(), c.getConfidence(),
					c.getMatchedStreet(), c.getMatchedNumber(), c.getPostalCode(), c.getLocality(), c.getReasons(),
					c.getProvider());
		}
	}

	/**
	 * Resolução geográfica. {@code provider}/{@code dataset}: proveniência do resultado do geocodificador.
	 * {@code error}: código da última falha da base (linha volta à fila), sem dado pessoal.
	 */
	record Geo(br.dev.deliveryintelligence.addresses.domain.GeoStatus status, Location location, List<String> reasons,
			List<CandidateView> candidates, String provider, String dataset, int attempts, String error) {

		static Geo from(ImportLine l) {
			Location location = l.getGeoLat() == null ? null
					: new Location(l.getGeoLat(), l.getGeoLng(), l.getGeoPrecision(), l.getGeoConfidence(),
							l.getGeoSource(), l.getGeoEntrance(), l.getGeoSnapM());
			return new Geo(l.getGeoStatus(), location, l.getGeoReasons(),
					l.getCandidates().stream().map(CandidateView::from).toList(), l.getGeoProvider(), l.getGeoDataset(),
					l.getGeoAttempts(), l.getGeoError());
		}
	}

	record LineResponse(int lineNo, String raw, boolean rawTruncated, Fields fields, String unparsed, List<Issue> issues,
			ImportLine.Status status, LineResolution resolution, boolean standalone, Integer stopGroup,
			boolean groupConfirmed, Geo geo) {

		static LineResponse from(ImportLine l) {
			List<Issue> issues = l.getIssues().stream().map(i -> new Issue(i, i.severity(), i.severity().acceptable())).toList();
			return new LineResponse(l.getLineNo(), l.getRawText(), l.isRawTruncated(), Fields.from(l.address()),
					l.address().unparsed(), issues, l.status(), l.getResolution(), l.isStandalone(), l.getStopGroup(),
					l.isGroupConfirmed(), Geo.from(l));
		}
	}

	/**
	 * Parada prevista. {@code basis}: {@code SINGLE}; {@code GEO_CONFIRMED} (mesmo texto + pontos de imóvel próximos e
	 * confiáveis); {@code USER_CONFIRMED}; {@code NEEDS_CONFIRMATION} (o usuário confirma ou separa); {@code TEXTUAL_KEY}
	 * (localização não exigida: indicação preliminar). Proximidade sozinha nunca junta linhas.
	 */
	record StopGroup(int stopGroup, List<Integer> lineNos, int parcels, String basis, Double maxDistanceMeters) {
	}

	record Stats(int lines, int ok, int warnings, int needsReview, int ignored, int stops) {
	}

	/**
	 * {@code blockers}: o que ainda impede o commit ({@code IMPORT_NOT_READY}, {@code LOCATION_PENDING},
	 * {@code GROUP_NOT_CONFIRMED}); vazio = pronto. {@code geoStats}: linhas por estado geográfico.
	 */
	record BatchResponse(UUID id, ImportBatch.Source source, Instant createdAt, Stats stats, boolean readyToCommit,
			List<String> blockers, UUID committedRouteId, List<StopGroup> stopGroups,
			Map<br.dev.deliveryintelligence.addresses.domain.GeoStatus, Long> geoStats, List<LineResponse> lines,
			Long version) {

		static BatchResponse from(ImportBatch b,
				br.dev.deliveryintelligence.addresses.infra.ImportProperties.Location settings) {
			List<LineResponse> lines = b.getLines().stream().map(LineResponse::from).toList();
			Map<ImportLine.Status, Long> byStatus = lines.stream()
				.collect(Collectors.groupingBy(LineResponse::status, Collectors.counting()));
			List<StopGroup> groups = b.groups(settings.rules(), settings.required()).stream()
				.map(g -> new StopGroup(g.stopGroup(), g.lines().stream().map(ImportLine::getLineNo).toList(),
						g.lines().size(), g.basis().name(), g.maxDistanceMeters()))
				.toList();
			Map<br.dev.deliveryintelligence.addresses.domain.GeoStatus, Long> geoStats = new java.util.TreeMap<>(
					lines.stream().collect(Collectors.groupingBy(l -> l.geo().status(), Collectors.counting())));
			List<String> blockers = b.getCommittedRouteId() != null ? List.of()
					: b.blockers(settings.rules(), settings.required());
			// Linhas sem grupo (sem número/localidade) e não ignoradas viram paradas individuais.
			long ungrouped = lines.stream().filter(l -> l.stopGroup() == null && l.status() != ImportLine.Status.IGNORED).count();
			Stats stats = new Stats(lines.size(), count(byStatus, ImportLine.Status.OK),
					count(byStatus, ImportLine.Status.WARNING), count(byStatus, ImportLine.Status.NEEDS_REVIEW),
					count(byStatus, ImportLine.Status.IGNORED), groups.size() + (int) ungrouped);
			return new BatchResponse(b.getId(), b.getSource(), b.getCreatedAt(), stats,
					blockers.isEmpty() && b.getCommittedRouteId() == null, blockers, b.getCommittedRouteId(), groups,
					geoStats, lines, b.getVersion());
		}

		private static int count(Map<ImportLine.Status, Long> byStatus, ImportLine.Status status) {
			return byStatus.getOrDefault(status, 0L).intValue();
		}
	}


}
