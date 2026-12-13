/**
 * Portas geográficas de cálculo viário (ADR-0004): matriz de distância/duração entre pontos. Adapters intercambiáveis
 * por configuração; o primeiro é OSRM self-hosted (ADR-0003). Nunca usa distância em linha reta como métrica.
 */
@org.springframework.modulith.ApplicationModule(displayName = "Routing")
package br.dev.deliveryintelligence.routing;
