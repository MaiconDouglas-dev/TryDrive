# Contexto do Projeto (para novas sessões de IA)

_Atualizado: 2026-12-12 · Fase atual: **1 — Core Backend, ciclo 1 (scaffold) concluído**_

**O quê:** SaaS "Delivery Intelligence" (nome provisório) — copiloto logístico para entregadores
autônomos brasileiros (Mercado Livre, Shopee, Amazon, transportadoras). Importa endereços, agrupa
encomendas em paradas, otimiza a ordem, executa offline, lembra endereços difíceis e (depois) mostra lucro real.

**Quem:** Maicon (PO, decide) · ChatGPT (CTO, revisa) · Claude (engenheiro, implementa).

**Local:** `~/Developer/delivery-intelligence` (git local, branch `main`, **sem remoto**).

**Stack (ADRs aceitas em 2026-12-12):** Java 21 + Spring Boot 4.x + PostgreSQL/PostGIS + Flyway (monólito
modular) · Flutter + Riverpod + Drift (offline-first) · OSRM self-hosted (matriz/rotas) · OR-Tools (ordem).

**Descoberta mais importante:** API de matriz cobrada por elemento é financeiramente inviável
(100 paradas ≈ US$ 51/otimização no Google). Roteamento precisa ser self-hosted. Ver `docs/architecture/COST_MODEL.md`.

**Regras críticas:** ver `CLAUDE.md`.

**Bloqueios:** token do GitHub MCP e repositório remoto (PO) — CI escrito mas nunca executado; Flutter não instalado (só Fase 3);
confirmar se REA é o "repositório de engenharia reversa" esperado.

**Mapa de documentos:** visão `docs/product/PRODUCT_VISION.md` · requisitos `docs/product/PRD.md` ·
arquitetura `docs/architecture/ARCHITECTURE.md` · dados `docs/architecture/DATA_MODEL.md` ·
custos `docs/architecture/COST_MODEL.md` · API `docs/api/API_CONTRACTS.md` · ADRs `docs/adr/` ·
segurança `docs/security/` · pesquisa `docs/research/` · MCPs `docs/tooling/MCP_SETUP.md` ·
roadmap `docs/ROADMAP.md` · backlog `docs/BACKLOG.md` · última sessão `docs/handoff/LAST_SESSION.md`.
