package br.dev.deliveryintelligence.subscriptions;

import java.util.Arrays;
import java.util.Optional;

/**
 * Catálogo de chaves de entitlement: o código conhece as chaves e seus tipos; os VALORES por plano vivem no banco
 * ({@code plan_entitlement}). Chave ausente num plano = mais restritivo (0 / false).
 */
public enum Entitlement {

	ROUTE_MAX_STOPS("route.max_stops", Type.LIMIT),
	IMPORT_CSV("import.csv", Type.FEATURE),
	OCR_LABELS("ocr.labels", Type.FEATURE),
	FINANCE_BASIC("finance.basic", Type.FEATURE),
	HISTORY_DAYS("history.days", Type.LIMIT),
	PREDICTIVE_DELIVERY("predictive.delivery", Type.FEATURE),
	AI_COPILOT("ai.copilot", Type.FEATURE),
	/** Otimizações ativas (na fila ou rodando) por usuário. */
	OPTIMIZATION_MAX_ACTIVE("optimization.max_active", Type.LIMIT),
	/** Pedidos de otimização por dia (proteção contra abuso). */
	OPTIMIZATION_DAILY_RUNS("optimization.daily_runs", Type.LIMIT);

	public enum Type {

		/** Valor inteiro (quantidade, dias). */
		LIMIT,
		/** Liga/desliga. */
		FEATURE

	}

	private final String key;

	private final Type type;

	Entitlement(String key, Type type) {
		this.key = key;
		this.type = type;
	}

	public String key() {
		return key;
	}

	public Type type() {
		return type;
	}

	public static Optional<Entitlement> byKey(String key) {
		return Arrays.stream(values()).filter(e -> e.key.equals(key)).findFirst();
	}

}
