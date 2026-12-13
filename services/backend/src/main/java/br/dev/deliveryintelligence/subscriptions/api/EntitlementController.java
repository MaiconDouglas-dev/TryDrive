package br.dev.deliveryintelligence.subscriptions.api;

import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import br.dev.deliveryintelligence.platform.CurrentUser;
import br.dev.deliveryintelligence.subscriptions.Entitlement;
import br.dev.deliveryintelligence.subscriptions.Entitlements;
import br.dev.deliveryintelligence.subscriptions.application.EntitlementService;
import br.dev.deliveryintelligence.subscriptions.domain.Plan;

@RestController
@RequestMapping("/api/v1")
class EntitlementController {

	private final EntitlementService service;

	EntitlementController(EntitlementService service) {
		this.service = service;
	}

	/** O que o usuário pode usar agora; o app esconde ou explica recursos a partir daqui. */
	@GetMapping("/me/entitlements")
	EntitlementsResponse mine(CurrentUser user) {
		Entitlements.EffectivePlan plan = service.current(user.id());
		return new EntitlementsResponse(new PlanRef(plan.planCode(), plan.planName()), plan.source(), plan.validUntil(),
				byKey(plan.values()));
	}

	/** Catálogo para a tela de planos. Preços são proposta e não há cobrança no MVP. */
	@GetMapping("/plans")
	List<PlanResponse> plans() {
		return service.catalog().stream()
			.map(p -> new PlanResponse(p.getCode(), p.getName(),
					p.getPriceCents() == null ? null : new Price(p.getPriceCents(), p.getCurrency(), p.getBillingPeriod()),
					byKey(p.values())))
			.toList();
	}

	private static Map<String, Object> byKey(Map<Entitlement, Object> values) {
		Map<String, Object> out = new LinkedHashMap<>();
		values.forEach((k, v) -> out.put(k.key(), v));
		return out;
	}

	record PlanRef(String code, String name) {
	}

	record EntitlementsResponse(PlanRef plan, Entitlements.Source source, Instant validUntil,
			Map<String, Object> entitlements) {
	}

	record Price(int cents, String currency, Plan.BillingPeriod period) {
	}

	record PlanResponse(String code, String name, Price price, Map<String, Object> entitlements) {
	}

}
