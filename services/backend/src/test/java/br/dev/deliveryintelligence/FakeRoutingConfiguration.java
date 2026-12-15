package br.dev.deliveryintelligence;

import java.util.List;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;

import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Primary;

import br.dev.deliveryintelligence.routing.Coordinate;
import br.dev.deliveryintelligence.routing.DistanceMatrixPort;
import br.dev.deliveryintelligence.routing.RoutePath;
import br.dev.deliveryintelligence.routing.RoutingPort;
import br.dev.deliveryintelligence.routing.RoutingUnavailableException;
import br.dev.deliveryintelligence.routing.SnapPort;
import br.dev.deliveryintelligence.routing.TravelMatrix;

/**
 * DUBLÊ DE TESTE do motor viário (o CI não tem OSRM): distância geodésica × 1,3 e 30 km/h, encaixe configurável,
 * falha e latência injetáveis. Nunca usado fora dos testes; o fluxo real é medido com o OSRM no benchmark ponta a ponta.
 */
@TestConfiguration(proxyBeanMethods = false)
public class FakeRoutingConfiguration {

	/** Comportamento controlado pelos testes (estático: o contexto Spring é compartilhado). */
	public static final class Control {

		public static final AtomicReference<Double> snapMeters = new AtomicReference<>(5.0);

		public static volatile boolean unavailable = false;

		/** Atraso por chamada de matriz (simula OSRM lento para testar cancelamento/estado). */
		public static volatile long matrixDelayMs = 0;

		public static final AtomicInteger matrixCalls = new AtomicInteger();

		public static void reset() {
			snapMeters.set(5.0);
			unavailable = false;
			matrixDelayMs = 0;
			matrixCalls.set(0);
		}

		private Control() {
		}

	}

	static double meters(Coordinate a, Coordinate b) {
		double r = 6_371_000;
		double dLat = Math.toRadians(b.lat() - a.lat());
		double dLng = Math.toRadians(b.lng() - a.lng());
		double h = Math.pow(Math.sin(dLat / 2), 2)
				+ Math.cos(Math.toRadians(a.lat())) * Math.cos(Math.toRadians(b.lat())) * Math.pow(Math.sin(dLng / 2), 2);
		return 2 * r * Math.asin(Math.sqrt(h)) * 1.3;
	}

	private static void check() {
		if (Control.unavailable) {
			throw new RoutingUnavailableException("UNREACHABLE_ENGINE", null);
		}
	}

	@Bean
	@Primary
	SnapPort fakeSnap() {
		return point -> {
			check();
			return new SnapPort.Snap(point, Control.snapMeters.get());
		};
	}

	@Bean
	@Primary
	DistanceMatrixPort fakeMatrix() {
		return points -> {
			check();
			Control.matrixCalls.incrementAndGet();
			if (Control.matrixDelayMs > 0) {
				try {
					Thread.sleep(Control.matrixDelayMs);
				}
				catch (InterruptedException e) {
					Thread.currentThread().interrupt();
				}
			}
			int n = points.size();
			long[][] d = new long[n][n];
			long[][] t = new long[n][n];
			for (int i = 0; i < n; i++) {
				for (int j = 0; j < n; j++) {
					if (i != j) {
						d[i][j] = Math.round(meters(points.get(i), points.get(j)));
						t[i][j] = Math.round(d[i][j] / 8.33);
					}
				}
			}
			return new TravelMatrix(d, t, "fake-test-double", true);
		};
	}

	@Bean
	@Primary
	RoutingPort fakeRouting() {
		return waypoints -> {
			check();
			long dist = 0;
			for (int i = 1; i < waypoints.size(); i++) {
				dist += Math.round(meters(waypoints.get(i - 1), waypoints.get(i)));
			}
			return new RoutePath(dist, Math.round(dist / 8.33), "fake", List.of(), new long[waypoints.size()], "fake-test-double", true);
		};
	}

}
