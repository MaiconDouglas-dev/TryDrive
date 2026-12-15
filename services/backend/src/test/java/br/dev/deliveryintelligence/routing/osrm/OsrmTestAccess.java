package br.dev.deliveryintelligence.routing.osrm;

import java.time.Duration;

import br.dev.deliveryintelligence.routing.DistanceMatrixPort;

/** Acesso de teste ao adapter OSRM (pacote interno) a partir de outros pacotes de teste. */
public final class OsrmTestAccess {

	private final String url;

	public OsrmTestAccess(String url) {
		this.url = url;
	}

	public DistanceMatrixPort matrixPort() {
		return new OsrmDistanceMatrixAdapter(new OsrmProperties(url, "driving", Duration.ofSeconds(2), Duration.ofSeconds(60), 250));
	}

}
