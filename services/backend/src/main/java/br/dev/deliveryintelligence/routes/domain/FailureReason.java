package br.dev.deliveryintelligence.routes.domain;

/** Motivo de entrega frustrada; base futura do Predictive Delivery (histórico por endereço). */
public enum FailureReason {

	RECIPIENT_ABSENT, ADDRESS_NOT_FOUND, REFUSED, ACCESS_DENIED, BUSINESS_CLOSED, DAMAGED, OTHER

}
