package br.dev.deliveryintelligence.users.infra;

import java.util.UUID;

import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Component;

import br.dev.deliveryintelligence.platform.privacy.PersonalDataContributor;
import br.dev.deliveryintelligence.platform.privacy.PersonalDataRows;

/** Perfil do entregador na exportação de dados. */
@Component
class ProfilePersonalData implements PersonalDataContributor {

	private final JdbcClient jdbc;

	ProfilePersonalData(JdbcClient jdbc) {
		this.jdbc = jdbc;
	}

	@Override
	public Section export(UUID userId) {
		var rows = PersonalDataRows.query(jdbc, """
				select display_name, base_city, platforms, nav_app, locale, theme, default_service_time_s, created_at,
				updated_at from user_profile where user_id = ?""", userId);
		return Section.of("profile", rows.isEmpty() ? null : rows.getFirst());
	}

}
