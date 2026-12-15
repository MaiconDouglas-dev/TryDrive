package br.dev.deliveryintelligence.geocoding.application;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Service;

import br.dev.deliveryintelligence.addresses.ImportGeocoding;
import br.dev.deliveryintelligence.addresses.ImportGeocoding.LineLocation;
import br.dev.deliveryintelligence.geocoding.GeocodingProperties;
import br.dev.deliveryintelligence.geocoding.GeocodingWorkerProperties;
import br.dev.deliveryintelligence.platform.InvalidInputException;
import br.dev.deliveryintelligence.platform.ServiceUnavailableException;
import br.dev.deliveryintelligence.platform.UnprocessableException;
import br.dev.deliveryintelligence.routing.Coordinate;
import br.dev.deliveryintelligence.routing.RoutingUnavailableException;
import br.dev.deliveryintelligence.routing.SnapPort;

/**
 * Escolha de candidato e pino manual (CTO REVIEW 005, Missão 3). Todo ponto escolhido pelo usuário é validado ANTES de
 * ser gravado: pino manual precisa estar na área coberta pela base; qualquer ponto precisa encaixar numa via a até
 * {@code snapReviewMeters} (hipótese urbana: 150 m, configurável). Acima de {@code snapFlagMeters} aceita com aviso.
 */
@Service
public class LocationService {

	public static final String OUTSIDE_COVERAGE = "OUTSIDE_COVERAGE";

	public static final String LOCATION_NOT_ROUTABLE = "LOCATION_NOT_ROUTABLE";

	public static final String ROUTING_UNAVAILABLE = "ROUTING_UNAVAILABLE";

	private final ImportGeocoding imports;

	private final SnapPort snap;

	private final JdbcClient jdbc;

	private final GeocodingProperties geo;

	private final GeocodingWorkerProperties worker;

	LocationService(ImportGeocoding imports, SnapPort snap, JdbcClient jdbc, GeocodingProperties geo,
			GeocodingWorkerProperties worker) {
		this.imports = imports;
		this.snap = snap;
		this.jdbc = jdbc;
		this.geo = geo;
		this.worker = worker;
	}

	public record Result(LineLocation location, List<String> warnings) {
	}

	public Result selectCandidate(UUID userId, UUID batchId, int lineNo, int rank, boolean remember, Long version) {
		var point = imports.candidate(userId, batchId, lineNo, rank);
		double d = snapDistance(point.lat(), point.lng());
		return new Result(imports.selectCandidate(userId, batchId, lineNo, rank, d, remember, version), warnings(d));
	}

	public Result pin(UUID userId, UUID batchId, int lineNo, double lat, double lng, String entrance, boolean remember,
			Long version) {
		imports.requireLine(userId, batchId, lineNo); // dono primeiro: linha alheia = 404, nunca 422 (anti-BOLA)
		InvalidInputException.check(lat >= -90 && lat <= 90, "lat", "Entre -90 e 90.");
		InvalidInputException.check(lng >= -180 && lng <= 180, "lng", "Entre -180 e 180.");
		if (!covered(lat, lng)) {
			throw new UnprocessableException(OUTSIDE_COVERAGE);
		}
		double d = snapDistance(lat, lng);
		return new Result(imports.pin(userId, batchId, lineNo, lat, lng, entrance, d, remember, version), warnings(d));
	}

	/** Dentro da área coberta = há endereço da base carregada a até {@code coverageRadiusMeters}. */
	private boolean covered(double lat, double lng) {
		return Boolean.TRUE.equals(jdbc.sql("""
				SELECT EXISTS (SELECT 1 FROM geo.cnefe_building
				               WHERE ST_DWithin(geom, CAST(ST_SetSRID(ST_MakePoint(:lng, :lat), 4326) AS geography), :r))""")
			.param("lat", lat)
			.param("lng", lng)
			.param("r", worker.coverageRadiusMeters())
			.query(Boolean.class)
			.single());
	}

	private double snapDistance(double lat, double lng) {
		double d;
		try {
			d = snap.nearest(new Coordinate(lat, lng)).distanceMeters();
		}
		catch (RoutingUnavailableException e) {
			throw new ServiceUnavailableException(ROUTING_UNAVAILABLE);
		}
		if (d > geo.snapReviewMeters()) {
			throw new UnprocessableException(LOCATION_NOT_ROUTABLE,
					Map.of("snapMeters", Math.round(d), "limitMeters", Math.round(geo.snapReviewMeters())));
		}
		return d;
	}

	private List<String> warnings(double d) {
		List<String> w = new ArrayList<>();
		if (d > geo.snapFlagMeters()) {
			w.add("SNAP_FLAG");
		}
		return w;
	}

}
