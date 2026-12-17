package br.dev.deliveryintelligence.routes.infra;

import java.util.Map;
import java.util.UUID;

import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Component;

import br.dev.deliveryintelligence.platform.privacy.PersonalDataContributor;
import br.dev.deliveryintelligence.platform.privacy.PersonalDataRows;

/**
 * Rotas do entregador na exportação: dados da rota (data, nome, partida e chegada, que são do próprio entregador) e
 * contagens. Paradas, encomendas e eventos de entrega trazem endereço, complemento e posição na casa de destinatários
 * (terceiros): ficam de fora e só entram como contagem.
 */
@Component
class RoutePersonalData implements PersonalDataContributor {

	private final JdbcClient jdbc;

	RoutePersonalData(JdbcClient jdbc) {
		this.jdbc = jdbc;
	}

	@Override
	public Section export(UUID userId) {
		var routes = PersonalDataRows.query(jdbc, """
				select r.id, r.service_date, r.name, r.vehicle_id, r.start_label, r.start_lat, r.start_lng, r.end_mode,
				r.end_label, r.end_lat, r.end_lng, r.archived_at, r.created_at, r.updated_at,
				(select count(*) from stop s where s.route_id = r.id and s.user_id = r.user_id) as stop_count,
				(select count(*) from parcel p where p.route_id = r.id and p.user_id = r.user_id) as parcel_count,
				(select count(*) from parcel p where p.route_id = r.id and p.user_id = r.user_id
					and p.status = 'DELIVERED') as delivered_count
				from route r where r.user_id = ? order by r.service_date desc, r.created_at desc""", userId);
		return new Section("routes", routes, Map.of(
				"stops", PersonalDataRows.count(jdbc, "select count(*) from stop where user_id = ?", userId),
				"parcels", PersonalDataRows.count(jdbc, "select count(*) from parcel where user_id = ?", userId),
				"deliveryEvents",
				PersonalDataRows.count(jdbc, "select count(*) from delivery_event where user_id = ?", userId)));
	}

}
