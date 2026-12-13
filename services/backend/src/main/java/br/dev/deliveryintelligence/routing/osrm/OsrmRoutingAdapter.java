package br.dev.deliveryintelligence.routing.osrm;

import java.util.List;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Component;

import br.dev.deliveryintelligence.routing.Coordinate;
import br.dev.deliveryintelligence.routing.NoRouteException;
import br.dev.deliveryintelligence.routing.RoutePath;
import br.dev.deliveryintelligence.routing.RoutingPort;
import br.dev.deliveryintelligence.routing.RoutingUnavailableException;

/** Percurso com geometria via OSRM {@code /route} (polyline6, geometria completa, sem passos de navegação). */
@Component
class OsrmRoutingAdapter implements RoutingPort {

	private static final Logger log = LoggerFactory.getLogger(OsrmRoutingAdapter.class);

	private final OsrmClient osrm;

	@org.springframework.beans.factory.annotation.Autowired
	OsrmRoutingAdapter(OsrmClient osrm) {
		this.osrm = osrm;
	}

	OsrmRoutingAdapter(OsrmProperties properties) {
		this(new OsrmClient(properties));
	}

	record RouteResponse(String code, List<Route> routes, List<OsrmClient.Waypoint> waypoints) {
	}

	record Route(Double distance, Double duration, String geometry, List<Leg> legs) {
	}

	record Leg(Double distance, Double duration) {
	}

	@Override
	public RoutePath route(List<Coordinate> waypoints) {
		osrm.checkPointCount(waypoints);
		long started = System.nanoTime();
		RouteResponse body = osrm.get("route", waypoints, "overview=full&geometries=polyline6&steps=false&alternatives=false",
				RouteResponse.class);
		if (body != null && "NoRoute".equals(body.code())) {
			throw new NoRouteException();
		}
		if (body == null || !"Ok".equals(body.code()) || body.routes() == null || body.routes().isEmpty()) {
			throw new RoutingUnavailableException(body == null || body.code() == null ? "EMPTY_RESPONSE" : body.code(), null);
		}
		Route best = body.routes().get(0);
		if (best.distance() == null || best.duration() == null || best.legs() == null
				|| best.legs().size() != waypoints.size() - 1) {
			throw new RoutingUnavailableException("MALFORMED_RESPONSE", null);
		}
		List<RoutePath.Leg> legs = best.legs().stream()
			.map(l -> new RoutePath.Leg(Math.round(l.distance()), Math.round(l.duration())))
			.toList();
		RoutePath path = new RoutePath(Math.round(best.distance()), Math.round(best.duration()), best.geometry(), legs,
				OsrmClient.snapDistances(body.waypoints(), waypoints.size()), "osrm", true);
		log.info("routing.osrm_route waypoints={} ms={}", waypoints.size(), (System.nanoTime() - started) / 1_000_000);
		return path;
	}

}
