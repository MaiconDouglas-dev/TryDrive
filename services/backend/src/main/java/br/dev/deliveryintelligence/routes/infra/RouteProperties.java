package br.dev.deliveryintelligence.routes.infra;

import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;

/**
 * @param maxStopsPerRoute teto técnico anti-abuso. O limite comercial (ex.: Free = 20) virá por entitlements
 * (ADR-0008, ciclo 6) e nunca por este valor.
 */
@ConfigurationProperties("di.routes")
public record RouteProperties(@DefaultValue("500") int maxStopsPerRoute, @DefaultValue("30") double mergeRadiusMeters) {
}
