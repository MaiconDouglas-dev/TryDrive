package br.dev.deliveryintelligence.platform.web;

import static org.assertj.core.api.Assertions.assertThat;

import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.annotation.Import;

import br.dev.deliveryintelligence.TestcontainersConfiguration;

/** Compressão é do servidor web: só aparece numa conexão de verdade, não no MockMvc. */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
@Import(TestcontainersConfiguration.class)
class CompressionIT {

	@Value("${local.server.port}")
	int port;

	@Test
	void largeJsonIsCompressedOnlyForClientsThatAskForIt() throws Exception {
		assertThat(encodingOf("/v3/api-docs", "gzip")).isEqualTo("gzip");
		assertThat(encodingOf("/v3/api-docs", "identity")).isNull();
	}

	@Test
	void smallResponsesAreSentAsTheyAre() throws Exception {
		assertThat(encodingOf("/actuator/health", "gzip")).isNull();
	}

	private String encodingOf(String path, String accepted) throws Exception {
		try (var client = HttpClient.newHttpClient()) {
			var request = HttpRequest.newBuilder(URI.create("http://127.0.0.1:" + port + path))
				.header("Accept-Encoding", accepted)
				.build();
			HttpResponse<Void> response = client.send(request, HttpResponse.BodyHandlers.discarding());
			assertThat(response.statusCode()).isEqualTo(200);
			return response.headers().firstValue("Content-Encoding").orElse(null);
		}
	}

}
