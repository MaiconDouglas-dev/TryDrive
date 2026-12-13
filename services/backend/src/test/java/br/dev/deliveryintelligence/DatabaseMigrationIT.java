package br.dev.deliveryintelligence;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.annotation.Import;
import org.springframework.jdbc.core.JdbcTemplate;

@SpringBootTest
@Import(TestcontainersConfiguration.class)
class DatabaseMigrationIT {

	@Autowired
	JdbcTemplate jdbc;

	@Test
	void flywayAppliesBaselineAndPostgisIsUsable() {
		Integer applied = jdbc.queryForObject(
				"select count(*) from flyway_schema_history where success and version = '1'", Integer.class);
		assertThat(applied).isEqualTo(1);

		assertThat(jdbc.queryForList("select extname from pg_extension", String.class))
			.contains("postgis", "citext");

		// Distância geodésica real entre dois pontos de São Paulo (~1,1 km): prova que geography funciona.
		Double meters = jdbc.queryForObject("""
				select ST_Distance(
				  ST_SetSRID(ST_MakePoint(-46.6333, -23.5505), 4326)::geography,
				  ST_SetSRID(ST_MakePoint(-46.6388, -23.5489), 4326)::geography)
				""", Double.class);
		assertThat(meters).isBetween(500.0, 1500.0);
	}

}
