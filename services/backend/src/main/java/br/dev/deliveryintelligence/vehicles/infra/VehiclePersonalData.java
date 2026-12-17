package br.dev.deliveryintelligence.vehicles.infra;

import java.util.UUID;

import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Component;

import br.dev.deliveryintelligence.platform.privacy.PersonalDataContributor;
import br.dev.deliveryintelligence.platform.privacy.PersonalDataRows;

/** Veículos do entregador (inclusive arquivados) na exportação de dados. */
@Component
class VehiclePersonalData implements PersonalDataContributor {

	private final JdbcClient jdbc;

	VehiclePersonalData(JdbcClient jdbc) {
		this.jdbc = jdbc;
	}

	@Override
	public Section export(UUID userId) {
		return Section.of("vehicles", PersonalDataRows.query(jdbc, """
				select id, type, name, fuel_type, consumption_km_per_unit, fuel_price_cents, cost_per_km_override_cents,
				capacity_volume_l, capacity_weight_kg, archived_at, created_at, updated_at
				from vehicle where user_id = ? order by created_at""", userId));
	}

}
