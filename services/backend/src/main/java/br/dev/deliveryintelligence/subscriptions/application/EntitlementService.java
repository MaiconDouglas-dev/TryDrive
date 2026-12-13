package br.dev.deliveryintelligence.subscriptions.application;

import java.time.Clock;
import java.time.Instant;
import java.util.List;
import java.util.UUID;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import br.dev.deliveryintelligence.subscriptions.Entitlement;
import br.dev.deliveryintelligence.subscriptions.Entitlements;
import br.dev.deliveryintelligence.subscriptions.domain.Plan;
import br.dev.deliveryintelligence.subscriptions.domain.Subscription;
import br.dev.deliveryintelligence.subscriptions.infra.PlanRepository;
import br.dev.deliveryintelligence.subscriptions.infra.SubscriptionProperties;
import br.dev.deliveryintelligence.subscriptions.infra.SubscriptionRepository;

@Service
public class EntitlementService implements Entitlements {

	private static final Logger log = LoggerFactory.getLogger(EntitlementService.class);

	private final PlanRepository plans;

	private final SubscriptionRepository subscriptions;

	private final SubscriptionProperties properties;

	private final Clock clock;

	EntitlementService(PlanRepository plans, SubscriptionRepository subscriptions, SubscriptionProperties properties,
			Clock clock) {
		this.plans = plans;
		this.subscriptions = subscriptions;
		this.properties = properties;
		this.clock = clock;
	}

	@Override
	@Transactional(readOnly = true)
	public EffectivePlan current(UUID userId) {
		Instant now = clock.instant();
		var subscription = subscriptions.findByUserIdAndStatus(userId, Subscription.Status.ACTIVE)
			.filter(s -> s.isInEffect(now));
		if (subscription.isPresent()) {
			var plan = plans.findByCode(subscription.get().getPlanCode()).filter(Plan::isActive);
			if (plan.isPresent()) {
				return effective(plan.get(), Source.SUBSCRIPTION, subscription.get().getEndsAt());
			}
			log.warn("subscriptions.inactive_plan planCode={} userId={}", subscription.get().getPlanCode(), userId);
		}
		Plan fallback = plans.findByCode(properties.defaultPlan())
			.orElseThrow(() -> new IllegalStateException("Plano padrão inexistente: " + properties.defaultPlan()));
		return effective(fallback, Source.DEFAULT, null);
	}

	@Override
	public int limit(UUID userId, Entitlement entitlement) {
		requireType(entitlement, Entitlement.Type.LIMIT);
		return (Integer) current(userId).values().get(entitlement);
	}

	@Override
	public boolean allows(UUID userId, Entitlement entitlement) {
		requireType(entitlement, Entitlement.Type.FEATURE);
		return (Boolean) current(userId).values().get(entitlement);
	}

	@Transactional(readOnly = true)
	public List<Plan> catalog() {
		return plans.findAllByActiveTrueOrderBySortOrder();
	}

	private static EffectivePlan effective(Plan plan, Source source, Instant validUntil) {
		return new EffectivePlan(plan.getCode(), plan.getName(), source, validUntil, plan.values());
	}

	private static void requireType(Entitlement entitlement, Entitlement.Type type) {
		if (entitlement.type() != type) {
			throw new IllegalArgumentException(entitlement.key() + " não é " + type);
		}
	}

}
