package br.dev.deliveryintelligence.routing.osrm;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.io.IOException;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.List;
import java.util.concurrent.atomic.AtomicReference;

import com.sun.net.httpserver.HttpServer;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;

import br.dev.deliveryintelligence.routing.Coordinate;
import br.dev.deliveryintelligence.routing.NoRouteException;
import br.dev.deliveryintelligence.routing.RoutePath;
import br.dev.deliveryintelligence.routing.RoutingUnavailableException;

/** Contrato do adapter {@code /route} contra servidor falso no formato documentado do OSRM. */
class OsrmRoutingAdapterTest {

	static final List<Coordinate> THREE = List.of(new Coordinate(-23.550520, -46.633309),
			new Coordinate(-23.561414, -46.655881), new Coordinate(-23.587416, -46.657634));

	HttpServer server;

	final AtomicReference<String> lastRequest = new AtomicReference<>();

	@AfterEach
	void stop() {
		if (server != null) {
			server.stop(0);
		}
	}

	@Test
	void parsesRouteWithLegsGeometryAndSnapDistances() throws Exception {
		serve(200, """
				{"code":"Ok","routes":[{"distance":5123.4,"duration":702.6,"geometry":"abc_polyline6",
				 "legs":[{"distance":2800.2,"duration":380.1},{"distance":2323.2,"duration":322.5}]}],
				 "waypoints":[{"distance":4.1},{"distance":7.9},{"distance":1.0}]}""");
		RoutePath path = adapter().route(THREE);

		assertThat(path.distanceMeters()).isEqualTo(5123);
		assertThat(path.durationSeconds()).isEqualTo(703);
		assertThat(path.geometryPolyline6()).isEqualTo("abc_polyline6");
		assertThat(path.legs()).containsExactly(new RoutePath.Leg(2800, 380), new RoutePath.Leg(2323, 323));
		assertThat(path.snapDistanceMeters()).containsExactly(4, 8, 1);
		assertThat(path.freeFlow()).isTrue();
		assertThat(lastRequest.get()).startsWith("/route/v1/driving/-46.633309,-23.550520;-46.655881,-23.561414;")
			.contains("overview=full").contains("geometries=polyline6").contains("steps=false");
		assertThat(path.toString()).doesNotContain("abc_polyline6");
	}

	@Test
	void noRouteIsADomainOutcomeNotAnOutage() throws Exception {
		serve(400, "{\"code\":\"NoRoute\",\"message\":\"Impossible route between points\"}");
		assertThatThrownBy(() -> adapter().route(THREE)).isInstanceOf(NoRouteException.class);
	}

	@Test
	void invalidQueryIsReportedAsUnavailableWithCode() throws Exception {
		serve(400, "{\"code\":\"InvalidQuery\",\"message\":\"Query string malformed\"}");
		assertThatThrownBy(() -> adapter().route(THREE))
			.isInstanceOfSatisfying(RoutingUnavailableException.class, e -> assertThat(e.reason()).isEqualTo("InvalidQuery"));
	}

	@Test
	void legCountMustMatchWaypoints() throws Exception {
		serve(200, "{\"code\":\"Ok\",\"routes\":[{\"distance\":1,\"duration\":1,\"geometry\":\"x\",\"legs\":[]}]}");
		assertThatThrownBy(() -> adapter().route(THREE))
			.isInstanceOfSatisfying(RoutingUnavailableException.class, e -> assertThat(e.reason()).isEqualTo("MALFORMED_RESPONSE"));
	}

	@Test
	void invalidCoordinatesNeverReachTheEngine() {
		assertThatThrownBy(() -> new Coordinate(91, 0)).isInstanceOf(IllegalArgumentException.class);
		assertThatThrownBy(() -> new Coordinate(0, -181)).isInstanceOf(IllegalArgumentException.class);
		assertThatThrownBy(() -> new Coordinate(Double.NaN, 0)).isInstanceOf(IllegalArgumentException.class);
	}

	private OsrmRoutingAdapter adapter() {
		return new OsrmRoutingAdapter(new OsrmProperties("http://127.0.0.1:" + server.getAddress().getPort(), "driving",
				Duration.ofSeconds(1), Duration.ofSeconds(2), 250));
	}

	private void serve(int status, String body) throws IOException {
		server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
		server.createContext("/", exchange -> {
			lastRequest.set(exchange.getRequestURI().toString());
			byte[] bytes = body.getBytes(StandardCharsets.UTF_8);
			exchange.getResponseHeaders().add("Content-Type", "application/json");
			exchange.sendResponseHeaders(status, bytes.length);
			exchange.getResponseBody().write(bytes);
			exchange.close();
		});
		server.start();
	}

}
