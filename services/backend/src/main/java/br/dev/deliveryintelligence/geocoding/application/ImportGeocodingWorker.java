package br.dev.deliveryintelligence.geocoding.application;

import java.util.ArrayList;
import java.util.List;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;

import br.dev.deliveryintelligence.addresses.ImportGeocoding;
import br.dev.deliveryintelligence.addresses.ImportGeocoding.Remembered;
import br.dev.deliveryintelligence.addresses.ImportGeocoding.Outcome;
import br.dev.deliveryintelligence.addresses.ImportGeocoding.PendingLine;
import br.dev.deliveryintelligence.geocoding.GeocodeCandidate;
import br.dev.deliveryintelligence.geocoding.GeocodingPort;
import br.dev.deliveryintelligence.geocoding.GeocodingProperties;
import br.dev.deliveryintelligence.geocoding.GeocodingQuery;
import br.dev.deliveryintelligence.geocoding.GeocodingResult;
import br.dev.deliveryintelligence.geocoding.GeocodingWorkerProperties;
import br.dev.deliveryintelligence.routing.Coordinate;
import br.dev.deliveryintelligence.routing.RoutingUnavailableException;
import br.dev.deliveryintelligence.routing.SnapPort;
import io.micrometer.core.instrument.MeterRegistry;
import io.micrometer.core.instrument.Timer;

/**
 * Geocodifica as linhas importadas em lotes, fora da requisição do usuário (CTO REVIEW 005, Missão 2). Ordem por
 * linha: memória privada do usuário → geocodificador → encaixe na via do melhor candidato. Cada linha é reivindicada
 * atomicamente ({@code SKIP LOCKED}), então várias instâncias podem rodar o worker. Nenhum endereço vai para log.
 */
@Component
public class ImportGeocodingWorker {

	private static final Logger log = LoggerFactory.getLogger(ImportGeocodingWorker.class);

	private final ImportGeocoding imports;

	private final GeocodingPort geocoder;

	private final SnapPort snap;

	private final GeocodingProperties geo;

	private final GeocodingWorkerProperties props;

	private final MeterRegistry meters;

	ImportGeocodingWorker(ImportGeocoding imports, GeocodingPort geocoder, SnapPort snap, GeocodingProperties geo,
			GeocodingWorkerProperties props, MeterRegistry meters) {
		this.imports = imports;
		this.geocoder = geocoder;
		this.snap = snap;
		this.geo = geo;
		this.props = props;
		this.meters = meters;
	}

	@Scheduled(fixedDelayString = "${di.geocoding.worker.delay:2s}", initialDelayString = "${di.geocoding.worker.initial-delay:5s}")
	void scheduled() {
		if (props.enabled()) {
			drain();
		}
	}

	/** Processa a fila até esvaziar. Devolve quantas linhas foram tratadas. */
	public int drain() {
		int total = 0;
		int n;
		while ((n = runOnce()) > 0) {
			total += n;
		}
		return total;
	}

	/** Um lote. */
	public int runOnce() {
		imports.failExhausted(props.maxAttempts(), props.staleAfter());
		List<PendingLine> lines = imports.claim(props.batchSize(), props.staleAfter(), props.maxAttempts());
		for (PendingLine line : lines) {
			Timer.Sample sample = Timer.start(meters);
			String outcome;
			try {
				outcome = process(line);
			}
			catch (RuntimeException e) {
				// Não deixa a linha presa: volta à fila. Só a classe do erro no log (sem endereço).
				log.warn("geocoding.line_failed line={} error={}", line.lineId(), e.getClass().getSimpleName());
				imports.retryLater(line.lineId(), line.inputKey(), line.claimedAt(), "INTERNAL_ERROR", props.maxAttempts());
				outcome = "ERROR";
			}
			sample.stop(meters.timer("di.geocoding.line", "outcome", outcome));
		}
		return lines.size();
	}

	private String process(PendingLine line) {
		var memory = imports.remembered(line.userId(), line.addressKey(), line.complement(), line.postalCode() != null);
		if (memory.isPresent() && memory.get().confirmed()) {
			imports.recordMemory(line.lineId(), line.inputKey(), line.claimedAt(), memory.get());
			return "MEMORY";
		}
		// memória que pode ser de outro lugar: entra como sugestão e a linha vai para revisão
		Remembered suggestion = memory.orElse(null);
		GeocodingResult result = geocoder.geocode(new GeocodingQuery(line.street(), line.number(), line.complement(),
				line.district(), line.city(), line.state(), line.postalCode()));
		String provider = result.provenance() == null ? null : result.provenance().provider();
		String dataset = result.provenance() == null ? null : result.provenance().datasetVersion();
		List<ImportGeocoding.Candidate> candidates = result.candidates().stream().map(ImportGeocodingWorker::toCandidate)
			.toList();
		switch (result.status()) {
			case UNAVAILABLE, NOT_LOADED -> {
				if (suggestion != null) {
					record(line, suggestion, ImportGeocoding.Status.NEEDS_REVIEW, List.of(), null, null, null, List.of());
					return "MEMORY_SUGGESTED";
				}
				imports.retryLater(line.lineId(), line.inputKey(), line.claimedAt(), "GEOCODER_" + result.status().name(),
						props.maxAttempts());
				return result.status().name();
			}
			case OUT_OF_COVERAGE -> record(line, suggestion, ImportGeocoding.Status.OUT_OF_COVERAGE, List.of(), provider, dataset,
					null, List.of());
			case NOT_FOUND -> record(line, suggestion, ImportGeocoding.Status.NOT_FOUND, List.of(), provider, dataset, null,
					List.of());
			case AMBIGUOUS -> record(line, suggestion, ImportGeocoding.Status.AMBIGUOUS, candidates, provider, dataset, null,
					List.of());
			case NEEDS_REVIEW -> record(line, suggestion, ImportGeocoding.Status.NEEDS_REVIEW, candidates, provider, dataset, null,
					List.of());
			case MATCHED -> {
				GeocodeCandidate best = result.best();
				try {
					double d = snap.nearest(new Coordinate(best.latitude(), best.longitude())).distanceMeters();
					if (d > geo.snapReviewMeters()) {
						record(line, suggestion, ImportGeocoding.Status.NEEDS_REVIEW, candidates, provider, dataset, d,
								List.of("SNAP_FAR"));
						return "SNAP_FAR";
					}
					record(line, suggestion, ImportGeocoding.Status.LOCATED, candidates, provider, dataset, d,
							d > geo.snapFlagMeters() ? List.of("SNAP_FLAG") : List.of());
				}
				catch (RoutingUnavailableException e) {
					record(line, suggestion, ImportGeocoding.Status.LOCATED, candidates, provider, dataset, null,
							List.of("SNAP_UNCHECKED"));
				}
			}
		}
		return result.status().name();
	}

	private void record(PendingLine line, Remembered suggestion, ImportGeocoding.Status status,
			List<ImportGeocoding.Candidate> candidates, String provider, String dataset, Double snapM, List<String> reasons) {
		if (suggestion != null) {
			List<String> why = new ArrayList<>(List.of("FROM_USER_MEMORY", "MEMORY_NEEDS_CONFIRMATION"));
			why.addAll(suggestion.doubts());
			List<ImportGeocoding.Candidate> all = new ArrayList<>();
			all.add(new ImportGeocoding.Candidate(suggestion.lat(), suggestion.lng(), "USER_MEMORY", 0.5, null, null, null,
					null, why, "USER_MEMORY"));
			all.addAll(candidates);
			List<String> lineReasons = new ArrayList<>(reasons);
			lineReasons.add("MEMORY_NEEDS_CONFIRMATION");
			status = ImportGeocoding.Status.NEEDS_REVIEW;
			candidates = all;
			reasons = lineReasons;
			provider = provider == null ? "USER_MEMORY" : provider;
		}
		imports.record(line.lineId(), line.inputKey(), line.claimedAt(),
				new Outcome(status, candidates, provider, dataset, snapM, reasons));
	}

	private static ImportGeocoding.Candidate toCandidate(GeocodeCandidate c) {
		return new ImportGeocoding.Candidate(c.latitude(), c.longitude(), c.precision().name(), c.confidence(),
				c.matchedStreet(), c.matchedNumber(), c.cep(), c.locality(), c.reasons(), c.provider());
	}

}
