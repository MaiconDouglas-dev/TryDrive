# Contexto do Projeto (para novas sessões de IA)

_Atualizado: 2026-12-13 · Fase atual: **2 — Routing Engine**, ciclo 2.3 (OR-Tools) concluído; 2.4 (geocodificação) aguarda revisão._

**O quê:** SaaS "Delivery Intelligence" (nome provisório) — copiloto logístico para entregadores autônomos
brasileiros (Mercado Livre, Shopee, Amazon, transportadoras). Importa endereços, agrupa encomendas em paradas, ordena,
executa com estados auditáveis e (depois) otimiza, funciona offline, lembra endereços difíceis e mostra lucro real.

**Quem:** Maicon (PO, decide) · ChatGPT (CTO, revisa) · Claude (engenheiro, implementa).

**Onde:** `~/Developer/delivery-intelligence` · GitHub privado `MaiconDouglas-dev/TryDrive` · CI GitHub Actions
(`backend-ci`, `./mvnw verify`) verde em todos os merges. Fluxo: branch `feat/…` → merge fast-forward na `main` quando o
PO pede → CI → branch apagada.

**Estado (2026-12-13):**
- **Fase 1 concluída** (7 ciclos): identity, users, vehicles, addresses (parser BR + importação), routes (rotas,
  paradas, encomendas, versões, estados), subscriptions (planos/entitlements), varredura automática de BOLA, logs sem
  PII. Resumo: `docs/handoff/PHASE1_REVIEW.md`.
- **Fase 2 aprovada** em 2026-12-13. Ciclo 2.1 na `main`: porta de matriz + adapter OSRM `/table`, validador
  independente, baselines (ordem original, vizinho mais próximo). Ciclo 2.2 concluído: OSRM real (recorte
  SP + Campinas, medições em `docs/research/OSRM_MEASUREMENTS.md`), adapter `/route`, correções da CTO REVIEW 002.
  Ciclo 2.3 concluído: OR-Tools 9.15 + `RouteOptimizer` (melhor válida entre OR-Tools e baselines), obrigatório ×
  preferência, preparação da reotimização, benchmarks (`docs/research/OPTIMIZATION_BENCHMARK.md`), pesquisa de
  geocodificação (`docs/research/GEOCODING_RESEARCH.md`).
- 9 módulos (`platform`, `identity`, `users`, `vehicles`, `addresses`, `routes`, `subscriptions`, `routing`,
  `optimization`), 7 migrações Flyway, fronteiras verificadas pelo Spring Modulith.
- Sem app mobile ainda (Fase 3). Sem geocodificação ainda (ciclo 2.4).

**Stack (ADRs 0001–0008 aceitas):** Java 21 + Spring Boot 4.2 + PostgreSQL 18/PostGIS 3.7 + Flyway (monólito
modular) · OSRM v26.11.0 self-hosted (matriz/rota) · OR-Tools 9.15.6755 · Flutter + Riverpod + Drift (Fase 3).

**Descoberta mais importante:** matriz cobrada por elemento é inviável (100 paradas ≈ US$ 51 por otimização no Google).
Roteamento é self-hosted. Ver `docs/architecture/COST_MODEL.md`.

**Regras críticas:** `CLAUDE.md` (isolamento por dono, endpoint novo ⇒ varredura de BOLA, logs sem PII, nada de
linha reta como métrica, nunca "ótimo" sem prova, sem push/downloads/serviços pagos sem autorização).

**Pendências do PO:** provedor de e-mail (reset de senha), valores dos planos pagos, atalho de entrega em 1 toque,
política de retenção (mecanismo pronto e desligado), exemplos reais de listas, GitHub MCP (token), PostgreSQL MCP.

**Mapa de documentos:** visão `docs/product/PRODUCT_VISION.md` · requisitos `docs/product/PRD.md` · planos
`docs/product/PLANS.md` · arquitetura `docs/architecture/ARCHITECTURE.md` · dados `docs/architecture/DATA_MODEL.md` ·
custos `docs/architecture/COST_MODEL.md` · otimização `docs/architecture/OPTIMIZATION_PLAN.md` · integração
`docs/architecture/INTEGRATION_REQUIREMENTS.md` · API `docs/api/API_CONTRACTS.md` · ADRs `docs/adr/` · segurança
`docs/security/` · pesquisa `docs/research/` · OSRM `infrastructure/routing/README.md` · roadmap `docs/ROADMAP.md` ·
backlog `docs/BACKLOG.md` · última sessão `docs/handoff/LAST_SESSION.md`.
