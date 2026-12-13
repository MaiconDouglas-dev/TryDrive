package br.dev.deliveryintelligence;

import org.springframework.boot.SpringApplication;

/** Executa a aplicação localmente com PostGIS em Testcontainers: {@code ./mvnw spring-boot:test-run}. */
public class TestBackendApplication {

	public static void main(String[] args) {
		SpringApplication.from(BackendApplication::main).with(TestcontainersConfiguration.class).run(args);
	}

}
