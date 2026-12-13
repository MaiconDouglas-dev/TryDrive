package br.dev.deliveryintelligence.routes.domain;

import java.util.EnumSet;
import java.util.Map;
import java.util.Set;

/**
 * Estado da entrega, por encomenda (PRD §4). A tabela de transições é a única fonte da verdade; tudo que não está
 * nela é inválido (409 {@code INVALID_TRANSITION}).
 */
public enum ParcelStatus {

	PENDING, EN_ROUTE, AT_STOP, DELIVERED, FAILED, RESCHEDULED, CANCELLED;

	private static final Map<ParcelStatus, Set<ParcelStatus>> ALLOWED = Map.of(
			PENDING, EnumSet.of(EN_ROUTE, RESCHEDULED, CANCELLED),
			EN_ROUTE, EnumSet.of(AT_STOP, PENDING, CANCELLED),
			AT_STOP, EnumSet.of(DELIVERED, FAILED, CANCELLED),
			FAILED, EnumSet.of(PENDING, RESCHEDULED),
			RESCHEDULED, EnumSet.of(PENDING),
			DELIVERED, EnumSet.noneOf(ParcelStatus.class),
			CANCELLED, EnumSet.noneOf(ParcelStatus.class));

	public boolean canMoveTo(ParcelStatus target) {
		return ALLOWED.get(this).contains(target);
	}

	public boolean isFinal() {
		return ALLOWED.get(this).isEmpty();
	}

	/** Ainda precisa ir até o local nesta rota. */
	public boolean isOpen() {
		return this == PENDING || this == EN_ROUTE || this == AT_STOP;
	}

}
