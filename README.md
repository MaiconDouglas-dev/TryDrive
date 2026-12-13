# Delivery Intelligence (nome provisório)

Plataforma SaaS de logística inteligente para entregadores autônomos brasileiros.
Proposta: **Mais entregas. Menos quilômetros. Mais dinheiro no seu bolso.**

> Status: **Fase 1 — Core Backend (em andamento)**. Existe o esqueleto do backend (Spring Boot 4.2,
> PostGIS, Flyway, segurança negar-por-padrão, CI). Ainda não há funcionalidades de negócio.

```bash
docker compose up -d --wait postgres
cd services/backend && ./mvnw verify
```

## Estrutura atual

```
.
├── CLAUDE.md                 # instruções essenciais para sessões de IA
├── docs/
│   ├── product/              # visão e PRD
│   ├── architecture/         # arquitetura, modelo de dados, custos
│   ├── api/                  # contratos iniciais da API (rascunho OpenAPI)
│   ├── research/             # concorrentes, engenharia reversa, auditoria do ambiente
│   ├── security/             # threat model e requisitos LGPD
│   ├── adr/                  # Architecture Decision Records
│   ├── tooling/              # MCPs e ferramentas de desenvolvimento
│   ├── handoff/              # contexto entre sessões (Claude ↔ ChatGPT)
│   ├── ROADMAP.md
│   └── BACKLOG.md
├── .mcp.json                 # MCPs do projeto (sem segredos)
└── .env.example
```

Também existem `services/backend/` (Spring Boot), `infrastructure/docker/postgis/` (imagem do banco),
`docker-compose.yml` e `.github/workflows/backend-ci.yml`. `apps/mobile`, `infrastructure/routing` e
`tests/benchmarks` serão criados nas Fases 2/3, quando houver conteúdo real (ver `docs/architecture/ARCHITECTURE.md` §Estrutura).

## Começando
Leia `docs/handoff/PROJECT_CONTEXT.md`.
