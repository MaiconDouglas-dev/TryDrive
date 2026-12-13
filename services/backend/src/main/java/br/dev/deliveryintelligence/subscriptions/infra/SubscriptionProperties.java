package br.dev.deliveryintelligence.subscriptions.infra;

import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;

/** @param defaultPlan plano de quem não tem assinatura vigente (código existente na tabela {@code plan}) */
@ConfigurationProperties("di.subscriptions")
public record SubscriptionProperties(@DefaultValue("FREE") String defaultPlan) {
}
