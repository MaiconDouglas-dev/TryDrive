/**
 * Planos, entitlements e assinaturas (ADR-0008). Outros módulos consultam limites só pela interface pública
 * {@link br.dev.deliveryintelligence.subscriptions.Entitlements}. Sem cobrança até a Fase 5.
 */
@org.springframework.modulith.ApplicationModule(displayName = "Subscriptions")
package br.dev.deliveryintelligence.subscriptions;
