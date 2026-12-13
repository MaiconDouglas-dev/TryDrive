package br.dev.deliveryintelligence.vehicles.infra;

import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;

/**
 * @param maxPerUser teto anti-abuso de veículos ativos por usuário. Não é limite de plano (esses virão por
 * entitlements, ADR-0008).
 */
@ConfigurationProperties("di.vehicles")
public record VehicleProperties(@DefaultValue("20") int maxPerUser) {
}
