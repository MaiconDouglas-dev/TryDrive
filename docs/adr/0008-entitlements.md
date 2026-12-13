# ADR-0008 — Planos via entitlements configuráveis
**Status:** Aceita · 2026-12-12 (aprovada pelo PO)
**Decisão:** Tabelas `plan`, `plan_entitlement`, `subscription`; serviço `EntitlementService.check(user, key)`. Preços e limites são dados (seed/config), nunca constantes no código. Sem pagamentos até a Fase 5.
**Consequências:** Permite testes A/B de limites e passe diário sem deploy.
