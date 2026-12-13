package br.dev.deliveryintelligence.addresses.api;

import java.net.URI;
import java.time.Instant;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.stream.Collectors;

import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import br.dev.deliveryintelligence.addresses.application.ImportService;
import br.dev.deliveryintelligence.addresses.domain.AddressIssue;
import br.dev.deliveryintelligence.addresses.domain.FixedAddress;
import br.dev.deliveryintelligence.addresses.domain.ImportBatch;
import br.dev.deliveryintelligence.addresses.domain.ImportLine;
import br.dev.deliveryintelligence.addresses.domain.LineResolution;
import br.dev.deliveryintelligence.addresses.domain.ParsedAddress;
import br.dev.deliveryintelligence.platform.CurrentUser;
import br.dev.deliveryintelligence.platform.InvalidInputException;

/**
 * Importação de endereços. A ligação com uma rota (e a criação das paradas) acontece no ciclo 5; aqui o lote é
 * revisado e mostra quantas paradas vai gerar.
 */
@RestController
@RequestMapping("/api/v1/imports")
class ImportController {

	private final ImportService service;

	ImportController(ImportService service) {
		this.service = service;
	}

	@PostMapping
	ResponseEntity<BatchResponse> create(CurrentUser user, @RequestBody CreateRequest request) {
		InvalidInputException.check("PASTE".equals(request.source()), "source", "Use PASTE.");
		ImportBatch batch = service.importPastedText(user.id(), request.text());
		return ResponseEntity.created(URI.create("/api/v1/imports/" + batch.getId())).body(BatchResponse.from(batch));
	}

	@GetMapping("/{id}")
	BatchResponse get(CurrentUser user, @PathVariable UUID id) {
		return BatchResponse.from(service.get(user.id(), id));
	}

	@PutMapping("/{id}/lines/{lineNo}")
	BatchResponse resolve(CurrentUser user, @PathVariable UUID id, @PathVariable int lineNo,
			@RequestBody ResolveRequest request) {
		ParsedAddress fixed = request.fields() == null ? null : request.fields().toParsed();
		return BatchResponse.from(service.resolveLine(user.id(), id, lineNo, request.resolution(), fixed,
				request.standalone(), request.version()));
	}

	record CreateRequest(String source, String text) {

		@Override
		public String toString() {
			return "CreateRequest[***]";
		}
	}

	record ResolveRequest(LineResolution resolution, Fields fields, Boolean standalone, Long version) {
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

	record LineResponse(int lineNo, String raw, boolean rawTruncated, Fields fields, String unparsed, List<Issue> issues,
			ImportLine.Status status, LineResolution resolution, boolean standalone, Integer stopGroup) {

		static LineResponse from(ImportLine l) {
			List<Issue> issues = l.getIssues().stream().map(i -> new Issue(i, i.severity(), i.severity().acceptable())).toList();
			return new LineResponse(l.getLineNo(), l.getRawText(), l.isRawTruncated(), Fields.from(l.address()),
					l.address().unparsed(), issues, l.status(), l.getResolution(), l.isStandalone(), l.getStopGroup());
		}
	}

	/**
	 * Parada prevista. {@code basis = TEXTUAL_KEY}: agrupamento só pelo texto normalizado (rua + número + CEP/cidade),
	 * indicação preliminar — a confirmação geográfica vem com a geocodificação (ciclo 2.4).
	 */
	record StopGroup(int stopGroup, List<Integer> lineNos, int parcels, String basis) {
	}

	record Stats(int lines, int ok, int warnings, int needsReview, int ignored, int stops) {
	}

	record BatchResponse(UUID id, ImportBatch.Source source, Instant createdAt, Stats stats, boolean readyToCommit,
			UUID committedRouteId, List<StopGroup> stopGroups, List<LineResponse> lines, Long version) {

		static BatchResponse from(ImportBatch b) {
			List<LineResponse> lines = b.getLines().stream().map(LineResponse::from).toList();
			Map<ImportLine.Status, Long> byStatus = lines.stream()
				.collect(Collectors.groupingBy(LineResponse::status, Collectors.counting()));
			List<StopGroup> groups = lines.stream().filter(l -> l.stopGroup() != null)
				.collect(Collectors.groupingBy(LineResponse::stopGroup,
						Collectors.mapping(LineResponse::lineNo, Collectors.toList())))
				.entrySet().stream().sorted(Map.Entry.comparingByKey())
				.map(e -> new StopGroup(e.getKey(), e.getValue(), e.getValue().size(), e.getValue().size() > 1 ? "TEXTUAL_KEY" : "SINGLE"))
				.toList();
			// Linhas sem grupo (sem número/localidade) e não ignoradas viram paradas individuais.
			long ungrouped = lines.stream().filter(l -> l.stopGroup() == null && l.status() != ImportLine.Status.IGNORED).count();
			Stats stats = new Stats(lines.size(), count(byStatus, ImportLine.Status.OK),
					count(byStatus, ImportLine.Status.WARNING), count(byStatus, ImportLine.Status.NEEDS_REVIEW),
					count(byStatus, ImportLine.Status.IGNORED), groups.size() + (int) ungrouped);
			return new BatchResponse(b.getId(), b.getSource(), b.getCreatedAt(), stats,
					b.isReadyToCommit() && b.getCommittedRouteId() == null, b.getCommittedRouteId(), groups, lines,
					b.getVersion());
		}

		private static int count(Map<ImportLine.Status, Long> byStatus, ImportLine.Status status) {
			return byStatus.getOrDefault(status, 0L).intValue();
		}
	}


}
