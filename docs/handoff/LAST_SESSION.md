# Última sessão — 2026-12-13 (Fase 1, ciclo 6: planos e entitlements)

_Handoffs anteriores: [ciclo 5](SESSION_2026-12-13_FASE1_CICLO5.md) · [ciclo 4](SESSION_2026-12-12_FASE1_CICLO4.md) · [ciclo 3](SESSION_2026-12-12_FASE1_CICLO3.md) · [ciclo 2](SESSION_2026-12-12_FASE1_CICLO2.md) · [ciclo 1](SESSION_2026-12-12_FASE1_CICLO1.md) · [Fase 0](SESSION_2026-12-12_FASE0.md)._

## HANDOFF — CHATGPT CTO

**Projeto:** Delivery Intelligence (nome interno provisório). Repositório privado `MaiconDouglas-dev/TryDrive`.

**Fase atual:** Fase 1 — Core Backend. Ciclo 6 (US-901) concluído localmente no branch `feat/entitlements`.
Ciclos 1–5 na `main` com CI verde. Branches já mergeadas foram apagadas (local e remoto) por instrução do PO; a regra
vale daqui em diante.

**Objetivo da sessão:** modelo de planos e limites configuráveis (ADR-0008), sem pagamentos, e o primeiro limite
aplicado de verdade: paradas por rota no plano grátis (PRD: Free = 20).

**Implementação realizada:**
- **Módulo `subscriptions`:** `plan` (com preço como dado), `plan_entitlement` (inteiro ou booleano) e
  `subscription` (origem MANUAL/STORE/PSP; uma ativa por usuário; vigência por data). Catálogo de chaves no código
  (`Entitlement`: `route.max_stops`, `import.csv`, `ocr.labels`, `finance.basic`, `history.days`,
  `predictive.delivery`, `ai.copilot`); valores só no banco. Chave ausente = mais restritivo.
- **API pública `Entitlements`** (`current`, `limit`, `allows`) consumida por `routes`.
- **Endpoints:** `GET /api/v1/me/entitlements` (plano vigente, origem, validade, valores) e `GET /api/v1/plans`
  (catálogo para a tela de planos).
- **Aplicação do limite:** o commit da importação calcula quantas paradas novas seriam criadas e, acima de
  `route.max_stops`, responde 403 `ENTITLEMENT_EXCEEDED` com chave e limite — na mesma transação, então nem a
  marcação do lote é gravada.
- **Migração V6** com os 4 planos semeados (FREE, DAY_PASS, PRO, PREMIUM) e seus valores.
- **Operação manual** de concessão de plano documentada em `docs/product/PLANS.md` (SQL), já que não há cobrança nem
  papel de administrador.

**Arquivos criados:** `db/migration/V6__plans_and_entitlements.sql`; `subscriptions/{package-info, Entitlement,
Entitlements}`, `subscriptions/domain/{Plan, EntitlementValue, Subscription}`,
`subscriptions/application/EntitlementService`, `subscriptions/infra/{PlanRepository, SubscriptionRepository,
SubscriptionProperties}`, `subscriptions/api/EntitlementController`; `platform/EntitlementExceededException`;
`subscriptions/api/EntitlementsIT`; `docs/product/PLANS.md`.

**Arquivos modificados:** `routes/domain/Route` (`newStopsFor`), `routes/application/RouteService` (checagem do
plano), `platform/web/ApiExceptionHandler` (403); `RouteTest`; docs: `API_CONTRACTS.md`, `DATA_MODEL.md`,
`BACKLOG.md`, `CHANGELOG.md`, `README.md`, `CLAUDE.md`.

**Decisões técnicas (para revisão):**
1. **403 `ENTITLEMENT_EXCEEDED`** (não 402 nem 409): a operação é válida, o plano é que não permite. Leva chave e
   limite para o app explicar e mostrar planos.
2. **Chave ausente = mais restritivo** (fail closed) + teste que garante que todo plano ativo define todo o catálogo.
3. **Preço como dado no plano**, nulo quando indefinido (FREE, DAY_PASS). Sem cobrança.
4. **Sem endpoint de concessão de plano**: evita autoelevação; concessão manual por SQL até existir pagamento ou papel
   de administrador.
5. **Plano padrão por configuração** (`di.subscriptions.default-plan`), não constante.

**Alternativas consideradas:** limites em `application.yml` (rejeitado pela ADR-0008: exige deploy); cache dos
entitlements (desnecessário agora: duas consultas pequenas por commit); papel ADMIN com endpoint de concessão (adiado:
superfície de ataque sem necessidade imediata).

**MCPs utilizados:** nenhum novo (sem API de biblioteca nova).

**Engenharia reversa:** não aplicada.

**Testes executados:** `./mvnw -B verify` → **BUILD SUCCESS**, 179 unitários + 66 de integração, 0 falhas.
- `EntitlementsIT` (7): integridade do catálogo semeado; 401 sem token; usuário sem assinatura ⇒ FREE/DEFAULT;
  catálogo ordenado com preço vindo do banco; **Free com limite+1 paradas ⇒ 403 sem nenhum efeito (rota vazia, lote
  ainda livre) e com exatamente o limite ⇒ ok**; assinatura PRO manual vigente eleva o limite só para aquele
  usuário; assinatura vencida ou de plano inativo ⇒ volta ao padrão. Os testes leem os limites do banco em vez de
  repeti-los.
- `RouteTest`: contagem de paradas novas (junções com existentes e entre si).

**Estado atual:** backend completo para o fluxo do dia, com plano grátis limitado. Nada commitado no branch
`feat/entitlements`.

**Problemas encontrados / riscos:**
- Valores além de Free = 20 são **hipóteses** (PRO 200, PREMIUM 500, DAY_PASS 200, histórico 7/365 dias, distribuição
  de recursos). Precisam de decisão comercial.
- `history.days` e os recursos ainda não implementados (CSV, OCR, finanças, preditivo, copiloto) existem só como dado.
- Concessão manual por SQL exige acesso ao banco; registrar quem concedeu fica para quando houver painel/admin.

**Decisões pendentes:**
1. Validar os valores dos planos pagos e do passe diário (tabela em `docs/product/PLANS.md`).
2. Confirmar 403 como resposta de bloqueio de plano.
3. Pendentes anteriores: atalho de entrega (1 toque), trava = posição atual, provedor de e-mail, retenção de lotes e
   eventos, exemplos reais de listas, PUT vs PATCH.

**Próxima etapa sugerida:** Ciclo 7, que fecha a Fase 1 — varredura automática de BOLA cobrindo todos os endpoints
autenticados (US-1001), mascaramento/garantia de ausência de PII em logs com teste (US-1002), padronização dos erros
de validação/JSON com `code`, e revisão final da Fase 1 para o CTO.

**Contexto técnico para revisão:** `subscriptions/application/EntitlementService.java`;
`subscriptions/domain/Plan.java` (fail closed); `routes/application/RouteService.java#commitImport`;
`db/migration/V6__plans_and_entitlements.sql`; `subscriptions/api/EntitlementsIT.java`; `docs/product/PLANS.md`.
