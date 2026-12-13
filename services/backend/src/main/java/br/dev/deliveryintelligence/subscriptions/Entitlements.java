package br.dev.deliveryintelligence.subscriptions;

import java.time.Instant;
import java.util.Map;
import java.util.UUID;

/** API pública: o plano vigente do usuário e seus limites. */
public interface Entitlements {

	EffectivePlan current(UUID userId);

	/** Valor de um {@link Entitlement.Type#LIMIT} (0 se o plano não define). */
	int limit(UUID userId, Entitlement entitlement);

	/** Valor de um {@link Entitlement.Type#FEATURE} (false se o plano não define). */
	boolean allows(UUID userId, Entitlement entitlement);

	enum Source {

		/** Sem assinatura vigente: plano padrão da configuração. */
		DEFAULT,
		SUBSCRIPTION

	}

	/**
	 * @param values valor por chave: {@code Integer} para LIMIT, {@code Boolean} para FEATURE
	 * @param validUntil fim da assinatura vigente (null = sem fim ou plano padrão)
	 */
	record EffectivePlan(String planCode, String planName, Source source, Instant validUntil,
			Map<Entitlement, Object> values) {
	}

}
