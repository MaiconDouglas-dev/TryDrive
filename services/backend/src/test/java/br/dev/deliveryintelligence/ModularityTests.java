package br.dev.deliveryintelligence;

import org.junit.jupiter.api.Test;
import org.springframework.modulith.core.ApplicationModules;

/** Falha o build se um módulo depender de tipos internos de outro ou houver ciclo (ADR-0001). */
class ModularityTests {

	@Test
	void moduleBoundariesAreRespected() {
		ApplicationModules.of(BackendApplication.class).verify();
	}

}
