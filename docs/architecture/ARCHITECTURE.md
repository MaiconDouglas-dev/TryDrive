# Arquitetura — Delivery Intelligence

_Versão 0.1 · 2026-12-12 · Status: proposta (ADRs em `docs/adr/` aguardam aprovação)_

## 1. Visão geral

```mermaid
flowchart LR
  subgraph Mobile["App Flutter (Android/iOS)"]
    UI[UI + Design System] --> ST[Riverpod state]
    ST --> LDB[(Drift / SQLite\noffline)]
    ST --> SQ[Fila de sync idempotente]
    SQ --> HTTP[Cliente HTTP Dio]
    ST --> NAV[Deep link Google Maps / Waze]
  end
  HTTP -->|HTTPS / JSON| API
  subgraph Backend["Monólito modular Spring Boot"]
    API[REST API + Spring Security] --> MOD[Módulos de domínio]
    MOD --> PORTS{{Portas}}
  end
  MOD --> PG[(PostgreSQL + PostGIS)]
  PORTS --> GEO[Geocoding adapters\nCEP + provedor]
  PORTS --> OSRM[OSRM self-hosted\n/table /route]
  PORTS --> ORT[OR-Tools in-process]
  UI --> TILES[Tiles vetoriais\nprovedor a definir]
```

## 2. Separação de responsabilidades geográficas (ADR-0004)
| Responsabilidade | Porta (backend) | Implementação inicial proposta | Alternativas |
|---|---|---|---|
| Geocodificação | `GeocodingPort` | Cadeia: normalização + CEP (BrasilAPI/ViaCEP, a validar termos) → provedor comercial barato (Geoapify/LocationIQ, a decidir por benchmark) → Nominatim self-hosted futuro | Google Geocoding (caro) |
| Renderização de mapa | (mobile) `MapView` | MapLibre Native (Flutter) + tiles de provedor pago (Stadia/MapTiler/Protomaps self-host, a decidir) | Mapbox SDK (MAU) |
| Rota viária (geometria) | `RoutingPort` | OSRM `/route` self-hosted | Valhalla, GraphHopper |
| Matriz distância/duração | `DistanceMatrixPort` | OSRM `/table` self-hosted (assimétrica) | Valhalla matrix, GraphHopper |
| Ordem das paradas | `RouteOptimizerPort` | Google OR-Tools (Java, routing library) in-process | Timefold, heurística própria |
| Navegação | (mobile) | Deep link para Google Maps / Waze | SDK próprio (futuro) |

O domínio só conhece as portas. Trocar fornecedor = novo adapter + configuração.

## 3. Módulos do backend (package by feature)
Criados **somente quando entram em escopo** (nada vazio):

| Módulo | Responsabilidade | Fase |
|---|---|---|
| `identity` | Credenciais, tokens, sessões, recuperação de senha | 1 |
| `users` | Perfil, preferências | 1 |
| `vehicles` | Veículos e custo/km | 1 |
| `addresses` | Normalização, parser BR, deduplicação, memória de endereços | 1 |
| ~~`deliveries`~~ | Unificado em `routes` no ciclo 5: paradas, encomendas e estados são o mesmo agregado da rota | — |
| `routes` | Rotas, versões, sequência manual, execução | 1 |
| `subscriptions` | Planos e entitlements (sem pagamento) | 1 |
| `geocoding` | `GeocodingPort` + `CnefeGeocoder` (base própria CNEFE 2022 no schema `geo`, candidatos com precisão e confiança) (✅ ciclo 2.4, sem API) | 2 |
| `routing` | Porta de matriz + adapter OSRM `/table` (✅ ciclo 2.1); `/route` depois | 2 |
| `optimization` | Problema, validador independente, baselines (✅ 2.1); OR-Tools, reotimização, limite de concorrência (✅ 2.3, corrigido na CTO REVIEW 004) | 2 |
| `sync` | Endpoint de sincronização offline, idempotência | 3 |
| `finance`, `analytics`, `notifications`, `integrations`, `address-intelligence` | — | 4+ |

Estrutura interna de um módulo (Hexagonal "leve"):
```
br.dev.deliveryintelligence.<modulo>/
  api/          # controllers, DTOs de request/response
  application/  # casos de uso (services transacionais)
  domain/       # entidades, value objects, regras, eventos
  infra/        # repositórios JPA, adapters externos
```
Interfaces só onde há substituição real (portas externas) ou fronteira entre módulos.
Fronteiras verificadas por **Spring Modulith** ou ArchUnit (decisão em ADR-0002; verificar compatibilidade
com a versão de Spring Boot escolhida via Context7 no scaffold).

## 4. Fluxo de dados principal
1. Importação → parser → normalização → dedupe → `ImportBatch` com issues.
2. Revisão do usuário → geocodificação (cache por endereço normalizado + memória do usuário primeiro).
3. Agrupamento em paradas → `Route` versão 1 (ordem manual).
4. Otimizar: snapshot das paradas → matriz OSRM (n+1)² → OR-Tools (time limit) → validação
   independente (todas as paradas, sem duplicata, restrições) → `RouteVersion` nova com `quality`.
5. Execução no app (offline-first) → fila de eventos → `POST /sync` com `Idempotency-Key`.
6. Reotimização: apenas paradas `PENDING/RESCHEDULED` não travadas, a partir da posição atual.

## 5. Otimização (resumo — detalhes em ADR-0005)
- Modelo: TSP/VRP de 1 veículo, nós assimétricos, depot de início e fim (ou fim livre via nó fantasma).
- Restrições progressivas: janelas (dimensão de tempo), tempo de serviço, posição travada, prioridade
  (penalidade ou precedência), paradas concluídas fixas.
- Heurística inicial `PATH_CHEAPEST_ARC` + metaheurística `GUIDED_LOCAL_SEARCH` com limite de tempo.
- Validador independente do solver (não confiar no solver para declarar validade).
- Baseline obrigatório: ordem original e vizinho mais próximo sobre a mesma matriz.
- Linha reta (haversine) somente para pré-agrupamento e fallback rotulado `APPROXIMATE_STRAIGHT_LINE`.

## 6. Mobile
Flutter estável (3.50.3 em 2026-12-12), Riverpod, Dio, Drift (SQLite), flutter_secure_storage para
tokens, go_router. MapLibre para mapa. Arquitetura feature-first com camada de dados local como fonte de
verdade na execução. Detalhes de pacotes serão validados via Context7 na Fase 3 (ADR-0006).

## 7. Infraestrutura
- Dev local (Mac M5, 16 GB): Docker Compose com `postgis/postgis` + OSRM com **extrato regional**
  (ex.: Grande São Paulo/Sudeste) — o Brasil inteiro provavelmente não cabe confortavelmente em 16 GB
  durante o pré-processamento (hipótese a medir).
- Produção inicial: 1 VM para app + Postgres gerenciado ou na mesma VM; 1 VM com RAM suficiente para OSRM Brasil.
- CI: GitHub Actions (build, testes, Testcontainers). Sem Kubernetes, sem microsserviços.
- Observabilidade: Actuator + Micrometer; logs estruturados sem PII.
- Redis apenas quando houver necessidade medida (rate limiting distribuído/cache).

### 7.1 Notas do scaffold (2026-12-12)
- Imagem `postgis/postgis` só publica amd64; usamos `infrastructure/docker/postgis/Dockerfile`
  (`postgres:18-bookworm` + `postgresql-18-postgis-3` do PGDG), nativa em arm64 e amd64, compartilhada por
  compose, Testcontainers e CI.
- `CREATE EXTENSION postgis` exige privilégio elevado: em produção as extensões serão criadas por um papel
  administrativo e a aplicação usará um papel sem superusuário (pendência para o deploy).
- Módulo `platform` concentra configuração transversal (segurança HTTP). Módulos de domínio entram por ciclo.

## 8. Escalabilidade
- Otimização é CPU-bound: executar em pool limitado com fila e timeout; se necessário, extrair para
  worker separado **do mesmo artefato** (perfil Spring) antes de pensar em microsserviço.
- Matriz cresce O(n²): cache por par de coordenadas arredondadas quando permitido; OSRM local não cobra por elemento.
- Particionar por `user_id` nas queries; índices compostos começando por `user_id`.

## 9. Estrutura do repositório (proposta revisada)
```
delivery-intelligence/
├── .claude/rules/            # regras específicas quando surgirem (sem pastas vazias)
├── .github/workflows/        # Fase 1
├── apps/mobile/              # Fase 3
├── services/backend/         # Fase 1 (Maven wrapper)
├── infrastructure/
│   ├── docker/               # Fase 1 (compose de dev)
│   └── routing/              # Fase 2 (scripts OSRM; dados .osm.pbf ignorados no git)
├── docs/ (product, architecture, api, research, security, adr, tooling, handoff, history)
├── tests/benchmarks/         # Fase 2 (datasets sintéticos + resultados)
├── CLAUDE.md, README.md, CHANGELOG.md, .mcp.json, .env.example, .gitignore
└── docker-compose.yml        # Fase 1
```
Mudanças em relação à proposta original: `infrastructure/database` removido (migrações ficam com
Flyway em `services/backend/src/main/resources/db/migration`, junto do código que as usa);
`.claude/agents` e `.claude/skills` só quando houver agente/skill concreto; `scripts/` só com script real;
adicionado `docs/tooling/`.
