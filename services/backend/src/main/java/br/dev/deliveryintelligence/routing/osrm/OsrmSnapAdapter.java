package br.dev.deliveryintelligence.routing.osrm;

import java.util.List;

import org.springframework.stereotype.Component;

import br.dev.deliveryintelligence.routing.Coordinate;
import br.dev.deliveryintelligence.routing.RoutingUnavailableException;
import br.dev.deliveryintelligence.routing.SnapPort;

/** {@code GET /nearest/v1/{profile}/{lon},{lat}?number=1}: ponto encaixado e distância até ele. */
@Component
class OsrmSnapAdapter implements SnapPort {

	private final OsrmClient client;

	OsrmSnapAdapter(OsrmClient client) {
		this.client = client;
	}

	record NearestWaypoint(Double distance, List<Double> location) {
	}

	record NearestResponse(String code, List<NearestWaypoint> waypoints) {
	}

	@Override
	public Snap nearest(Coordinate point) {
		NearestResponse r = client.getOne("nearest", point, "number=1", NearestResponse.class);
		if (r == null || !"Ok".equals(r.code()) || r.waypoints() == null || r.waypoints().isEmpty()
				|| r.waypoints().get(0).location() == null || r.waypoints().get(0).location().size() != 2) {
			throw new RoutingUnavailableException("INVALID_RESPONSE", null);
		}
		NearestWaypoint w = r.waypoints().get(0);
		return new Snap(new Coordinate(w.location().get(1), w.location().get(0)),
				w.distance() == null ? 0 : w.distance());
	}

}
