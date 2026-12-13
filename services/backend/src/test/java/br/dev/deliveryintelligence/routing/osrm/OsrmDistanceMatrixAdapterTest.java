package br.dev.deliveryintelligence.routing.osrm;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.io.IOException;
import java.net.InetSocketAddress;
import java.net.ServerSocket;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.List;
import java.util.concurrent.atomic.AtomicReference;

import com.sun.net.httpserver.HttpServer;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;

import br.dev.deliveryintelligence.routing.Coordinate;
import br.dev.deliveryintelligence.routing.RoutingUnavailableException;
import br.dev.deliveryintelligence.routing.TravelMatrix;

/** Contrato do adapter contra um servidor HTTP falso com o formato documentado do OSRM {@code /table}. */
class OsrmDistanceMatrixAdapterTest {

	static final List<Coordinate> THREE = List.of(new Coordinate(-22.905600, -47.060800),
			new Coordinate(-22.910000, -47.050000), new Coordinate(-22.920000, -47.070000));

	HttpServer server;

	final AtomicReference<String> lastRequest = new AtomicReference<>();

	@AfterEach
	void stop() {
		if (server != null) {
			server.stop(0);
		}
	}

	@Test
	void parsesAsymmetricMatrixRoundingAndMarkingUnreachable() throws Exception {
		serve(200, """
				{"code":"Ok",
				 "durations":[[0,192.6,382.8],[199,0,null],[344.7,222.3,0]],
				 "distances":[[0,1886.89,3791.3],[1824,0,null],[3275.36,2361.73,0]]}""", 0);
		TravelMatrix m = adapter(5).matrix(THREE);

		assertThat(m.durationSeconds()[0][1]).isEqualTo(193);
		assertThat(m.durationSeconds()[1][0]).isEqualTo(199);
		assertThat(m.distanceMeters()[2][0]).isEqualTo(3275);
		assertThat(m.reachable(1, 2)).isFalse();
		assertThat(m.durationSeconds()[1][2]).isEqualTo(TravelMatrix.UNREACHABLE);
		assertThat(m.provider()).isEqualTo("osrm");
		assertThat(m.freeFlow()).isTrue();
		// OSRM usa longitude,latitude; sem fallback_speed (estimativa em linha reta).
		assertThat(lastRequest.get()).isEqualTo("/table/v1/driving/-47.060800,-22.905600;-47.050000,-22.910000;"
				+ "-47.070000,-22.920000?annotations=duration,distance");
		assertThat(lastRequest.get()).doesNotContain("fallback");
	}

	@Test
	void reportsHowFarEachPointWasSnappedToTheRoad() throws Exception {
		serve(200, """
				{"code":"Ok","durations":[[0,1,2],[1,0,3],[2,3,0]],"distances":[[0,1,2],[1,0,3],[2,3,0]],
				 "sources":[{"distance":3.2},{"distance":12.7},{"distance":2412.9}]}""", 0);
		TravelMatrix m = adapter(5).matrix(THREE);
		assertThat(m.snapDistanceMeters()).containsExactly(3, 13, 2413);
		assertThat(m.poorlySnapped(500)).containsExactly(2);
	}

	@Test
	void osrmErrorCodeIsReportedWithoutTheMessage() throws Exception {
		serve(400, "{\"code\":\"TooBig\",\"message\":\"Too many table coordinates\"}", 0);
		assertThatThrownBy(() -> adapter(5).matrix(THREE))
			.isInstanceOfSatisfying(RoutingUnavailableException.class, e -> assertThat(e.reason()).isEqualTo("TooBig"));
	}

	@Test
	void nonOkCodeInSuccessfulResponseIsAnError() throws Exception {
		serve(200, "{\"code\":\"NoTable\"}", 0);
		assertThatThrownBy(() -> adapter(5).matrix(THREE))
			.isInstanceOfSatisfying(RoutingUnavailableException.class, e -> assertThat(e.reason()).isEqualTo("NoTable"));
	}

	@Test
	void malformedMatrixIsRejected() throws Exception {
		serve(200, "{\"code\":\"Ok\",\"durations\":[[0,1],[1,0]],\"distances\":[[0,1],[1,0]]}", 0);
		assertThatThrownBy(() -> adapter(5).matrix(THREE))
			.isInstanceOfSatisfying(RoutingUnavailableException.class, e -> assertThat(e.reason()).isEqualTo("MALFORMED_RESPONSE"));
	}

	@Test
	void engineDownOrSlowIsUnavailable() throws Exception {
		int closedPort;
		try (ServerSocket socket = new ServerSocket(0)) {
			closedPort = socket.getLocalPort();
		}
		OsrmDistanceMatrixAdapter down = new OsrmDistanceMatrixAdapter(new OsrmProperties("http://127.0.0.1:" + closedPort,
				"driving", Duration.ofMillis(500), Duration.ofSeconds(1), 5));
		assertThatThrownBy(() -> down.matrix(THREE))
			.isInstanceOfSatisfying(RoutingUnavailableException.class, e -> assertThat(e.reason()).isEqualTo("UNREACHABLE_ENGINE"));

		serve(200, "{\"code\":\"Ok\"}", 1500);
		OsrmDistanceMatrixAdapter slow = new OsrmDistanceMatrixAdapter(new OsrmProperties(baseUrl(), "driving",
				Duration.ofMillis(500), Duration.ofMillis(300), 5));
		assertThatThrownBy(() -> slow.matrix(THREE))
			.isInstanceOfSatisfying(RoutingUnavailableException.class, e -> assertThat(e.reason()).isEqualTo("UNREACHABLE_ENGINE"));
	}

	@Test
	void pointLimitsAreEnforcedBeforeCallingTheEngine() throws Exception {
		serve(200, "{}", 0);
		assertThatThrownBy(() -> adapter(2).matrix(THREE)).isInstanceOf(IllegalArgumentException.class);
		assertThatThrownBy(() -> adapter(5).matrix(THREE.subList(0, 1))).isInstanceOf(IllegalArgumentException.class);
		assertThat(lastRequest.get()).isNull();
	}

	@Test
	void coordinatesNeverAppearInToString() {
		assertThat(THREE.get(0).toString()).doesNotContain("22.9").doesNotContain("47.0");
	}

	private OsrmDistanceMatrixAdapter adapter(int maxPoints) {
		return new OsrmDistanceMatrixAdapter(
				new OsrmProperties(baseUrl(), "driving", Duration.ofSeconds(1), Duration.ofSeconds(2), maxPoints));
	}

	private String baseUrl() {
		return "http://127.0.0.1:" + server.getAddress().getPort();
	}

	private void serve(int status, String body, long delayMs) throws IOException {
		server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
		server.createContext("/", exchange -> {
			lastRequest.set(exchange.getRequestURI().toString());
			try {
				Thread.sleep(delayMs);
			}
			catch (InterruptedException ignored) {
				Thread.currentThread().interrupt();
			}
			byte[] bytes = body.getBytes(StandardCharsets.UTF_8);
			exchange.getResponseHeaders().add("Content-Type", "application/json");
			exchange.sendResponseHeaders(status, bytes.length);
			exchange.getResponseBody().write(bytes);
			exchange.close();
		});
		server.start();
	}

}
