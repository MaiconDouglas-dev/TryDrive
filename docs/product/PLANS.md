# Planos e entitlements

_2026-12-13 · Fase 1, ciclo 6 · ADR-0008 · US-901. Sem cobrança até a Fase 5._

## Princípio
O código conhece as **chaves** e seus tipos (`subscriptions.Entitlement`); os **valores** por plano e os preços são
**dados** (`plan`, `plan_entitlement`). Mudar um limite ou preço não exige deploy de código — só uma migração ou
atualização no banco. Chave ausente num plano vale o mais restritivo (0 / false).

## Catálogo atual (semeado na V6)
| Chave | Tipo | FREE | DAY_PASS | PRO | PREMIUM | Aplicado hoje? |
|---|---|---|---|---|---|---|
| `route.max_stops` | limite | **20** | 200 | 200 | 500 | ✅ no commit da importação |
| `import.csv` | recurso | não | sim | sim | sim | ⏳ (CSV ainda não existe) |
| `ocr.labels` | recurso | não | sim | sim | sim | ⏳ Fase 4 |
| `finance.basic` | recurso | não | não | sim | sim | ⏳ Fase 4 |
| `history.days` | limite | 7 | 7 | 365 | 365 | ⏳ |
| `predictive.delivery` | recurso | não | não | não | sim | ⏳ Fase 6 |
| `ai.copilot` | recurso | não | não | não | sim | ⏳ Fase 6 |

| Plano | Preço semeado |
|---|---|
| FREE | — |
| DAY_PASS | — (a definir) |
| PRO | R$ 19,90/mês |
| PREMIUM | R$ 34,90/mês |

**Só `FREE` = 20 paradas vem do PRD.** Os demais valores (200, 500, 7/365 dias, distribuição de recursos por plano e
o passe diário) são **hipóteses de trabalho** para a validação comercial — decisão do PO. O teto técnico de 500
paradas por rota (`di.routes.max-stops-per-route`) vale para todos.

## Plano vigente
1. Assinatura `ACTIVE` do usuário, dentro da vigência (`starts_at ≤ agora < ends_at`, `ends_at` nulo = sem fim) e
   de plano ativo ⇒ esse plano (`source: SUBSCRIPTION`).
2. Caso contrário ⇒ `di.subscriptions.default-plan` (padrão `FREE`, `source: DEFAULT`).

Uma assinatura ativa por usuário (índice único). Não há endpoint para o usuário se dar um plano.

## Conceder um plano manualmente (MVP, antes de pagamentos)
Operação no banco, por pessoa autorizada, nunca pelo app:

```sql
-- Encerra a atual (se houver) e concede PRO por 30 dias.
UPDATE subscription SET status = 'CANCELLED', version = version + 1
 WHERE user_id = '<uuid>' AND status = 'ACTIVE';
INSERT INTO subscription (id, user_id, plan_code, status, starts_at, ends_at, source, created_at, version)
VALUES (gen_random_uuid(), '<uuid>', 'PRO', 'ACTIVE', now(), now() + interval '30 days', 'MANUAL', now(), 0);
```

Ao expirar, o usuário volta ao plano padrão automaticamente (a vigência é checada a cada consulta).

## Bloqueio
Operação acima do plano ⇒ **403** `ENTITLEMENT_EXCEEDED` com `entitlement` e `limit`, para o app explicar o motivo
e mostrar os planos (`GET /api/v1/plans`). A checagem acontece na mesma transação da operação: nada é gravado
parcialmente (no commit da importação, nem a marcação do lote).
