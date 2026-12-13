package br.dev.deliveryintelligence.subscriptions.domain;

import java.util.EnumMap;
import java.util.HashSet;
import java.util.Map;
import java.util.Set;

import jakarta.persistence.CollectionTable;
import jakarta.persistence.Column;
import jakarta.persistence.ElementCollection;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.FetchType;
import jakarta.persistence.Id;
import jakarta.persistence.JoinColumn;
import jakarta.persistence.Table;

import org.hibernate.annotations.Immutable;

import br.dev.deliveryintelligence.subscriptions.Entitlement;

/** Plano comercial. Somente leitura para a aplicação: alterado por migração ou operação no banco. */
@Entity
@Immutable
@Table(name = "plan")
public class Plan {

	public enum BillingPeriod {

		MONTH, DAY

	}

	@Id
	@Column(length = 20)
	private String code;

	@Column(nullable = false, length = 60)
	private String name;

	@Column(nullable = false)
	private boolean active;

	@Column(name = "price_cents")
	private Integer priceCents;

	@Column(length = 3)
	private String currency;

	@Enumerated(EnumType.STRING)
	@Column(name = "billing_period", length = 10)
	private BillingPeriod billingPeriod;

	@Column(name = "sort_order", nullable = false)
	private int sortOrder;

	@ElementCollection(fetch = FetchType.EAGER)
	@CollectionTable(name = "plan_entitlement", joinColumns = @JoinColumn(name = "plan_code"))
	private Set<EntitlementValue> entitlements = new HashSet<>();

	protected Plan() {
	}

	/**
	 * Valores do catálogo conhecido. Chave ausente ou de tipo errado = mais restritivo (0 / false): na dúvida, nega.
	 * Chaves que o código não conhece são ignoradas.
	 */
	public Map<Entitlement, Object> values() {
		Map<Entitlement, Object> values = new EnumMap<>(Entitlement.class);
		for (Entitlement e : Entitlement.values()) {
			values.put(e, e.type() == Entitlement.Type.LIMIT ? 0 : Boolean.FALSE);
		}
		for (EntitlementValue v : entitlements) {
			Entitlement.byKey(v.key()).ifPresent(e -> {
				if (e.type() == Entitlement.Type.LIMIT && v.valueInt() != null) {
					values.put(e, v.valueInt());
				}
				else if (e.type() == Entitlement.Type.FEATURE && v.valueBool() != null) {
					values.put(e, v.valueBool());
				}
			});
		}
		return values;
	}

	/** Chaves do catálogo que este plano não define com o tipo correto (para o teste de integridade dos dados). */
	public Set<Entitlement> missingOrMistyped() {
		Set<Entitlement> missing = new HashSet<>(Set.of(Entitlement.values()));
		for (EntitlementValue v : entitlements) {
			Entitlement.byKey(v.key()).ifPresent(e -> {
				boolean typed = e.type() == Entitlement.Type.LIMIT ? v.valueInt() != null : v.valueBool() != null;
				if (typed) {
					missing.remove(e);
				}
			});
		}
		return missing;
	}

	public String getCode() {
		return code;
	}

	public String getName() {
		return name;
	}

	public boolean isActive() {
		return active;
	}

	public Integer getPriceCents() {
		return priceCents;
	}

	public String getCurrency() {
		return currency;
	}

	public BillingPeriod getBillingPeriod() {
		return billingPeriod;
	}

	public int getSortOrder() {
		return sortOrder;
	}

}
