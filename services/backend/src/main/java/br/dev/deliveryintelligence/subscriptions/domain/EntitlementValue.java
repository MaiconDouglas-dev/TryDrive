package br.dev.deliveryintelligence.subscriptions.domain;

import jakarta.persistence.Column;
import jakarta.persistence.Embeddable;

/** Uma linha de {@code plan_entitlement}: inteiro ou booleano (CHECK no banco garante só um). */
@Embeddable
public record EntitlementValue(@Column(name = "key", length = 60) String key,
		@Column(name = "value_int") Integer valueInt, @Column(name = "value_bool") Boolean valueBool) {

	public Object value() {
		return valueInt != null ? valueInt : valueBool;
	}

}
