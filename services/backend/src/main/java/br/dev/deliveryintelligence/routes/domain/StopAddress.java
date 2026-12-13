package br.dev.deliveryintelligence.routes.domain;

/**
 * Cópia do endereço no momento da importação. A entidade de endereço compartilhada entre rotas (com
 * geocodificação e memória) chega na Fase 2/3; até lá a parada é autossuficiente.
 */
public record StopAddress(String street, String number, String district, String city, String state,
		String postalCode) {
}
