/**
 * Otimização da ordem das paradas (ADR-0005). Separado do cálculo viário: recebe uma {@code TravelMatrix} pronta.
 * Toda sequência, de qualquer estratégia, passa pelo {@link br.dev.deliveryintelligence.optimization.RouteValidator}
 * independente; nenhuma estratégia declara a própria solução válida ou ótima.
 */
@org.springframework.modulith.ApplicationModule(displayName = "Optimization")
package br.dev.deliveryintelligence.optimization;
