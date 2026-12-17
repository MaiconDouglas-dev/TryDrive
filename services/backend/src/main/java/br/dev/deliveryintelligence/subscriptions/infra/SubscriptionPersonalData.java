package br.dev.deliveryintelligence.subscriptions.infra;

import java.util.UUID;

import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Component;

import br.dev.deliveryintelligence.platform.privacy.PersonalDataContributor;
import br.dev.deliveryintelligence.platform.privacy.PersonalDataRows;

/** Histórico de planos na exportação de dados (não há dados de pagamento no sistema). */
@Component
class SubscriptionPersonalData implements PersonalDataContributor {

	private final JdbcClient jdbc;

	SubscriptionPersonalData(JdbcClient jdbc) {
		this.jdbc = jdbc;
	}

	@Override
	public Section export(UUID userId) {
		return Section.of("subscriptions", PersonalDataRows.query(jdbc, """
				select plan_code, status, starts_at, ends_at, source, created_at
				from subscription where user_id = ? order by created_at""", userId));
	}

}
