package br.dev.deliveryintelligence;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;

/**
 * Monólito modular (ADR-0001). Cada subpacote direto é um módulo de aplicação verificado pelo
 * Spring Modulith ({@code ModularityTests}).
 */
@SpringBootApplication
public class BackendApplication {

	public static void main(String[] args) {
		SpringApplication.run(BackendApplication.class, args);
	}

}
