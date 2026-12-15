package br.dev.deliveryintelligence.routing.osrm;

import java.net.URI;
import java.net.http.HttpClient;
import java.util.List;
import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import java.util.stream.Collectors;

import org.springframework.http.client.JdkClientHttpRequestFactory;
import org.springframework.stereotype.Component;
import org.springframework.web.client.RestClient;
import org.springframework.web.client.RestClientException;
import org.springframework.web.client.RestClientResponseException;

import br.dev.deliveryintelligence.routing.Coordinate;
import br.dev.deliveryintelligence.routing.NoRouteException;
import br.dev.deliveryintelligence.routing.RoutingUnavailableException;

/** HTTP comum aos serviços do OSRM: URL, timeouts e tradução de erros. Nunca registra coordenadas. */
@Component
class OsrmClient {

	private static final Pattern CODE = Pattern.compile("\"code\"\\s*:\\s*\"([A-Za-z]+)\"");

	private final RestClient client;

	private final OsrmProperties properties;

	OsrmClient(OsrmProperties properties) {
		this.properties = properties;
		JdkClientHttpRequestFactory factory = new JdkClientHttpRequestFactory(
				HttpClient.newBuilder().connectTimeout(properties.connectTimeout()).build());
		factory.setReadTimeout(properties.readTimeout());
		this.client = RestClient.builder().requestFactory(factory).build();
	}

	OsrmProperties properties() {
		return properties;
	}

	void checkPointCount(List<Coordinate> points) {
		if (points == null || points.size() < 2 || points.size() > properties.maxPoints()) {
			throw new IllegalArgumentException("Entre 2 e " + properties.maxPoints() + " pontos");
		}
	}

	/** {@code service} = "table" ou "route". OSRM usa longitude,latitude; a URI é montada sem escape (só dígitos e ;,.-). */
	<T> T get(String service, List<Coordinate> points, String query, Class<T> type) {
		String coordinates = points.stream()
			.map(p -> String.format(Locale.ROOT, "%.6f,%.6f", p.lng(), p.lat()))
			.collect(Collectors.joining(";"));
		URI uri = URI.create(properties.baseUrl().replaceAll("/+$", "") + "/" + service + "/v1/" + properties.profile()
				+ "/" + coordinates + "?" + query);
		try {
			return client.get().uri(uri).retrieve().body(type);
		}
		catch (RestClientResponseException ex) {
			String code = errorCode(ex);
			if ("NoRoute".equals(code)) {
				throw new NoRouteException();
			}
			throw new RoutingUnavailableException(code, ex);
		}
		catch (RestClientException ex) {
			throw new RoutingUnavailableException("UNREACHABLE_ENGINE", ex);
		}
	}

	/** Serviço de um ponto só ({@code nearest}): mesma tradução de erros, sem o limite mínimo de 2 pontos. */
	<T> T getOne(String service, Coordinate point, String query, Class<T> type) {
		return get(service, List.of(point), query, type);
	}

	/** Código do OSRM no corpo do erro (ex.: TooBig, InvalidQuery, NoTable, NoRoute), sem repassar a mensagem. */
	private static String errorCode(RestClientResponseException ex) {
		Matcher m = CODE.matcher(ex.getResponseBodyAsString());
		return m.find() ? m.group(1) : "HTTP_" + ex.getStatusCode().value();
	}

	record Waypoint(Double distance) {
	}

	static long[] snapDistances(List<Waypoint> waypoints, int expected) {
		if (waypoints == null || waypoints.size() != expected) {
			return null;
		}
		long[] snap = new long[expected];
		for (int i = 0; i < expected; i++) {
			Double d = waypoints.get(i) == null ? null : waypoints.get(i).distance();
			snap[i] = d == null ? 0 : Math.round(d);
		}
		return snap;
	}

}
