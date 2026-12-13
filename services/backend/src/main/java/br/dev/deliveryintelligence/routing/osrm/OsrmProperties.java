package br.dev.deliveryintelligence.routing.osrm;

import java.time.Duration;

import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;

/**
 * @param baseUrl OSRM self-hosted (nunca o servidor público de demonstração em produção)
 * @param maxPoints precisa ser ≤ {@code --max-table-size} do osrm-routed (padrão do OSRM: 100)
 */
@ConfigurationProperties("di.routing.osrm")
public record OsrmProperties(@DefaultValue("http://localhost:5000") String baseUrl,
		@DefaultValue("driving") String profile, @DefaultValue("2s") Duration connectTimeout,
		@DefaultValue("30s") Duration readTimeout, @DefaultValue("250") int maxPoints) {
}
