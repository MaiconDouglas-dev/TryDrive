package br.dev.deliveryintelligence.platform.privacy;

import java.sql.Array;
import java.sql.SQLException;
import java.sql.Timestamp;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

import org.springframework.jdbc.core.simple.JdbcClient;

/** Consulta para exportação: linhas como mapas com tipos que o JSON entende (datas ISO-8601, arrays como listas). */
public final class PersonalDataRows {

	private PersonalDataRows() {
	}

	public static List<Map<String, Object>> query(JdbcClient jdbc, String sql, Object... params) {
		return jdbc.sql(sql).params(params).query().listOfRows().stream().map(PersonalDataRows::normalize).toList();
	}

	public static long count(JdbcClient jdbc, String sql, Object... params) {
		return jdbc.sql(sql).params(params).query(Long.class).single();
	}

	private static Map<String, Object> normalize(Map<String, Object> row) {
		Map<String, Object> out = new LinkedHashMap<>();
		row.forEach((key, value) -> out.put(camel(key), value(value)));
		return out;
	}

	private static Object value(Object value) {
		if (value instanceof Timestamp ts) {
			return ts.toInstant().toString();
		}
		if (value instanceof java.sql.Date date) {
			return date.toLocalDate().toString();
		}
		if (value instanceof java.time.temporal.TemporalAccessor temporal) {
			return temporal.toString();
		}
		if (value instanceof Array array) {
			try {
				return Arrays.asList((Object[]) array.getArray());
			}
			catch (SQLException ex) {
				throw new IllegalStateException(ex);
			}
		}
		return value;
	}

	private static String camel(String column) {
		StringBuilder out = new StringBuilder();
		boolean upper = false;
		for (char c : column.toCharArray()) {
			if (c == '_') {
				upper = true;
			}
			else {
				out.append(upper ? Character.toUpperCase(c) : c);
				upper = false;
			}
		}
		return out.toString();
	}

}
