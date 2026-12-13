package br.dev.deliveryintelligence.routing.osrm;

import java.util.List;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Component;

import br.dev.deliveryintelligence.routing.Coordinate;
import br.dev.deliveryintelligence.routing.DistanceMatrixPort;
import br.dev.deliveryintelligence.routing.RoutingUnavailableException;
import br.dev.deliveryintelligence.routing.TravelMatrix;

/**
 * Matriz via OSRM {@code /table} (ADR-0003). Durações sem trânsito real (free-flow). Pares sem caminho vêm como
 * {@code null} e viram {@link TravelMatrix#UNREACHABLE} — sem {@code fallback_speed}, que estimaria em linha reta.
 */
@Component
class OsrmDistanceMatrixAdapter implements DistanceMatrixPort {

	private static final Logger log = LoggerFactory.getLogger(OsrmDistanceMatrixAdapter.class);

	private final OsrmClient osrm;

	@org.springframework.beans.factory.annotation.Autowired
	OsrmDistanceMatrixAdapter(OsrmClient osrm) {
		this.osrm = osrm;
	}

	/** Conveniência para testes sem Spring. */
	OsrmDistanceMatrixAdapter(OsrmProperties properties) {
		this(new OsrmClient(properties));
	}

	record TableResponse(String code, List<List<Double>> durations, List<List<Double>> distances,
			List<OsrmClient.Waypoint> sources) {
	}

	@Override
	public TravelMatrix matrix(List<Coordinate> points) {
		osrm.checkPointCount(points);
		long started = System.nanoTime();
		TableResponse body;
		try {
			body = osrm.get("table", points, "annotations=duration,distance", TableResponse.class);
		}
		catch (br.dev.deliveryintelligence.routing.NoRouteException ex) {
			throw new RoutingUnavailableException("NoRoute", ex);
		}
		if (body == null || !"Ok".equals(body.code()) || body.durations() == null || body.distances() == null) {
			throw new RoutingUnavailableException(body == null || body.code() == null ? "EMPTY_RESPONSE" : body.code(), null);
		}
		int n = points.size();
		TravelMatrix matrix = new TravelMatrix(toMatrix(body.distances(), n), toMatrix(body.durations(), n), "osrm", true,
				OsrmClient.snapDistances(body.sources(), n));
		log.info("routing.osrm_table points={} elements={} ms={}", n, (long) n * n, (System.nanoTime() - started) / 1_000_000);
		return matrix;
	}

	private static long[][] toMatrix(List<List<Double>> rows, int n) {
		if (rows.size() != n) {
			throw new RoutingUnavailableException("MALFORMED_RESPONSE", null);
		}
		long[][] m = new long[n][n];
		for (int i = 0; i < n; i++) {
			List<Double> row = rows.get(i);
			if (row == null || row.size() != n) {
				throw new RoutingUnavailableException("MALFORMED_RESPONSE", null);
			}
			for (int j = 0; j < n; j++) {
				Double v = row.get(j);
				m[i][j] = v == null ? TravelMatrix.UNREACHABLE : Math.round(v);
			}
		}
		return m;
	}

}
