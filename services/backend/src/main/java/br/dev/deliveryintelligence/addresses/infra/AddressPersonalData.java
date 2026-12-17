package br.dev.deliveryintelligence.addresses.infra;

import java.util.Map;
import java.util.UUID;

import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Component;

import br.dev.deliveryintelligence.platform.privacy.PersonalDataContributor;
import br.dev.deliveryintelligence.platform.privacy.PersonalDataRows;

/**
 * Importações na exportação: só os metadados dos lotes. As linhas importadas e a memória de endereços são endereços
 * de destinatários (terceiros) e entram só como contagem.
 */
@Component
class AddressPersonalData implements PersonalDataContributor {

	private final JdbcClient jdbc;

	AddressPersonalData(JdbcClient jdbc) {
		this.jdbc = jdbc;
	}

	@Override
	public Section export(UUID userId) {
		var batches = PersonalDataRows.query(jdbc, """
				select id, source, line_count, created_at, committed_route_id, committed_at
				from import_batch where user_id = ? order by created_at desc""", userId);
		return new Section("imports", batches, Map.of(
				"importLines", PersonalDataRows.count(jdbc, "select count(*) from import_line where user_id = ?", userId),
				"addressMemories",
				PersonalDataRows.count(jdbc, "select count(*) from address_memory where user_id = ?", userId)));
	}

}
