/**
 * Geocodificação (ciclo 2.4, ADR-0004): endereço brasileiro → lista de candidatos com precisão e confiança. A primeira
 * implementação é a base própria do CNEFE 2022 (IBGE) no schema {@code geo}; provedores externos ficam atrás da mesma
 * porta, só se autorizados. Nunca escolhe em silêncio entre candidatos ambíguos e nunca trata ponto de rua, localidade ou
 * setor como imóvel. Não registra endereços em log.
 */
@org.springframework.modulith.ApplicationModule(displayName = "Geocoding", allowedDependencies = "addresses :: text")
package br.dev.deliveryintelligence.geocoding;
