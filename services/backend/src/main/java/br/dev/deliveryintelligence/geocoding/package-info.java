/**
 * Geocodificação (ciclos 2.4–2.5, ADR-0004): endereço brasileiro → candidatos com precisão e confiança, e a
 * orquestração da resolução geográfica das linhas importadas (worker da fila, escolha de candidato, pino manual com
 * validação de cobertura e de acesso viário). O estado fica no módulo {@code addresses} (API {@code ImportGeocoding});
 * o encaixe na via vem do módulo {@code routing}. A primeira fonte é a base própria do CNEFE 2022 (IBGE) no schema
 * {@code geo}; provedores externos ficam atrás de {@link br.dev.deliveryintelligence.geocoding.GeocodingPort}, só se
 * autorizados. Nunca escolhe em silêncio entre candidatos ambíguos e nunca trata ponto de rua como imóvel. Não registra
 * endereços nem coordenadas em log.
 */
@org.springframework.modulith.ApplicationModule(displayName = "Geocoding",
		allowedDependencies = { "addresses", "addresses :: text", "routing", "platform" })
package br.dev.deliveryintelligence.geocoding;
