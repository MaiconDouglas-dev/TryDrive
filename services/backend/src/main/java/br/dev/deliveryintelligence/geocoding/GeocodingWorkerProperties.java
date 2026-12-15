package br.dev.deliveryintelligence.geocoding;

import java.time.Duration;

import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;

/**
 * Worker da fila de geocodificação das linhas importadas.
 * @param staleAfter linha em processamento há mais que isto (worker caiu) volta para a fila
 * @param maxAttempts tentativas com a base indisponível antes de desistir (a linha fica PENDING com o erro)
 * @param coverageRadiusMeters pino manual precisa estar a até isto de algum endereço da base carregada
 */
@ConfigurationProperties("di.geocoding.worker")
public record GeocodingWorkerProperties(@DefaultValue("true") boolean enabled, @DefaultValue("50") int batchSize,
		@DefaultValue("2m") Duration staleAfter, @DefaultValue("10") int maxAttempts,
		@DefaultValue("2000") double coverageRadiusMeters) {
}
