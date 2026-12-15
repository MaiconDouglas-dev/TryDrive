package br.dev.deliveryintelligence.routes.planning;

import java.time.Duration;

import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;

/**
 * Fila e worker de otimização (CTO REVIEW 005, Missões 5–6). Valores padrão = hipóteses técnicas medidas no ciclo 2.4
 * (uma resolução ≈ 1 núcleo durante todo o limite de tempo).
 *
 * @param workerEnabled worker agendado nesta instância (testes chamam o worker direto)
 * @param maxRunningPerInstance resoluções simultâneas nesta instância (0 = núcleos − 1)
 * @param maxRunningGlobal resoluções simultâneas somando todas as instâncias (conferido no banco)
 * @param maxQueuedGlobal pedidos na fila (QUEUED) acima disto ⇒ 503 {@code OPTIMIZATION_QUEUE_FULL}
 * @param queueTtl pedido parado na fila além disto expira (FAILED/EXPIRED)
 * @param staleAfter execução sem batimento além disto: worker caiu ⇒ volta para a fila (até {@code maxAttempts})
 * @param heartbeat intervalo do batimento enquanto roda
 * @param maxAttempts tentativas por pedido (motor de rotas fora, worker caiu)
 * @param defaultDepartureTime partida assumida para rotas de outro dia sem {@code departureTime}
 */
@ConfigurationProperties("di.optimization")
public record OptimizationProperties(@DefaultValue("true") boolean workerEnabled,
		@DefaultValue("0") int maxRunningPerInstance, @DefaultValue("8") int maxRunningGlobal,
		@DefaultValue("200") int maxQueuedGlobal, @DefaultValue("15m") Duration queueTtl,
		@DefaultValue("2m") Duration staleAfter, @DefaultValue("5s") Duration heartbeat,
		@DefaultValue("3") int maxAttempts, @DefaultValue("08:00") java.time.LocalTime defaultDepartureTime) {

	public int instanceCap() {
		return maxRunningPerInstance > 0 ? maxRunningPerInstance
				: Math.max(1, Runtime.getRuntime().availableProcessors() - 1);
	}

}
