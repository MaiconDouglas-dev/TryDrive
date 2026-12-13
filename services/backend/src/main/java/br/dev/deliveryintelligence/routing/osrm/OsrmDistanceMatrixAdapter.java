package br.dev.deliveryintelligence.routing.osrm;

import java.net.URI;
import java.net.http.HttpClient;
import java.util.List;
import java.util.Locale;
import java.util.stream.Collectors;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.client.JdkClientHttpRequestFactory;
import org.springframework.stereotype.Component;
import org.springframework.web.client.RestClient;
import org.springframework.web.client.RestClientException;
import org.springframework.web.client.RestClientResponseException;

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

	private final RestClient client;

	private final OsrmProperties properties;

	OsrmDistanceMatrixAdapter(OsrmProperties properties) {
		this.properties = properties;
		JdkClientHttpRequestFactory factory = new JdkClientHttpRequestFactory(
				HttpClient.newBuilder().connectTimeout(properties.connectTimeout()).build());
		factory.setReadTimeout(properties.readTimeout());
		this.client = RestClient.builder().requestFactory(factory).build();
	}

	record TableResponse(String code, List<List<Double>> durations, List<List<Double>> distances) {
	}

	@Override
	public TravelMatrix matrix(List<Coordinate> points) {
		if (points == null || points.size() < 2 || points.size() > properties.maxPoints()) {
			throw new IllegalArgumentException("Entre 2 e " + properties.maxPoints() + " pontos");
		}
		// OSRM usa longitude,latitude. Só dígitos, ponto, sinal, vírgula e ponto e vírgula: URI válida sem escape.
		String coordinates = points.stream()
			.map(p -> String.format(Locale.ROOT, "%.6f,%.6f", p.lng(), p.lat()))
			.collect(Collectors.joining(";"));
		URI uri = URI.create(properties.baseUrl().replaceAll("/+$", "") + "/table/v1/" + properties.profile() + "/"
				+ coordinates + "?annotations=duration,distance");
		long started = System.nanoTime();
		TableResponse body;
		try {
			body = client.get().uri(uri).retrieve().body(TableResponse.class);
		}
		catch (RestClientResponseException ex) {
			throw new RoutingUnavailableException(errorCode(ex), ex);
		}
		catch (RestClientException ex) {
			throw new RoutingUnavailableException("UNREACHABLE_ENGINE", ex);
		}
		if (body == null || !"Ok".equals(body.code()) || body.durations() == null || body.distances() == null) {
			throw new RoutingUnavailableException(body == null || body.code() == null ? "EMPTY_RESPONSE" : body.code(), null);
		}
		int n = points.size();
		TravelMatrix matrix = new TravelMatrix(toMatrix(body.distances(), n), toMatrix(body.durations(), n), "osrm", true);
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

	/** Código do OSRM no corpo do erro (ex.: TooBig, InvalidQuery, NoTable), sem repassar a mensagem. */
	private static String errorCode(RestClientResponseException ex) {
		String body = ex.getResponseBodyAsString();
		var m = java.util.regex.Pattern.compile("\"code\"\\s*:\\s*\"([A-Za-z]+)\"").matcher(body);
		return m.find() ? m.group(1) : "HTTP_" + ex.getStatusCode().value();
	}

}
