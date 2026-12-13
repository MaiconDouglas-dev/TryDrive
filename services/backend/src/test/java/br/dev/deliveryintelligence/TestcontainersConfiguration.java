package br.dev.deliveryintelligence;

import java.nio.file.Path;

import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.boot.testcontainers.service.connection.ServiceConnection;
import org.springframework.context.annotation.Bean;
import org.testcontainers.images.builder.ImageFromDockerfile;
import org.testcontainers.postgresql.PostgreSQLContainer;
import org.testcontainers.utility.DockerImageName;

/**
 * PostgreSQL + PostGIS para testes, construído a partir do mesmo Dockerfile usado no
 * docker-compose de desenvolvimento (infrastructure/docker/postgis), nativo em amd64 e arm64.
 */
@TestConfiguration(proxyBeanMethods = false)
public class TestcontainersConfiguration {

	static final String POSTGIS_IMAGE = "delivery-intelligence/postgis:18-3";

	private static final Path POSTGIS_DOCKERFILE = Path.of("../../infrastructure/docker/postgis/Dockerfile");

	@Bean
	@ServiceConnection
	PostgreSQLContainer postgresContainer() {
		// Nome estável + deleteOnExit=false: reaproveita o cache de camadas do Docker entre execuções.
		String image = new ImageFromDockerfile(POSTGIS_IMAGE, false)
			.withDockerfile(POSTGIS_DOCKERFILE)
			.get();
		return new PostgreSQLContainer(DockerImageName.parse(image).asCompatibleSubstituteFor("postgres"));
	}

}
