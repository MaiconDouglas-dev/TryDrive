# Última sessão — 2026-12-12 (Fase 1, ciclo 1: scaffold do backend)

Sessão anterior (Fase 0): `docs/handoff/SESSION_2026-12-12_FASE0.md`.

## HANDOFF — CHATGPT CTO

**Projeto:** Delivery Intelligence (nome interno provisório).

**Fase atual:** Fase 1 — Core Backend. Ciclo 1 (US-101: scaffold + banco + migrações + CI) concluído localmente.

**Objetivo da sessão:** Com as ADRs 0001–0008 aprovadas pelo PO, criar a fundação executável do backend:
Spring Boot com Maven Wrapper, PostgreSQL/PostGIS em Docker, Flyway V1, segurança base, verificação de
fronteiras de módulos, testes de integração com Testcontainers e workflow de CI. Sem funcionalidades de negócio.

**Implementação realizada:**
- Projeto gerado pelo Spring Initializr oficial (Boot 4.2.0, Java 21) e ajustado.
- Spring Modulith **2.2.0 GA** (o Initializr sugeria 2.2.0-M1, um milestone — trocado); só `starter-core` e `starter-test`.
- springdoc-openapi 3.3.0 (compila contra Boot 4.2.0; conferido no POM publicado).
- Módulo `platform` com `SecurityConfiguration`: API stateless, CSRF desligado (Bearer, sem cookies), Basic/form/logout
  desligados, 401 sem `WWW-Authenticate`, **negar por padrão**; públicos só health/info, OpenAPI e `/error`.
- `application.yml`: `ddl-auto=validate`, `open-in-view=false`, ProblemDetail (RFC 9457), stacktrace/mensagem de erro
  nunca expostos, Actuator só `health,info`, virtual threads. `application-prod.yml`: credenciais só por env, springdoc desligado.
- Flyway `V1__baseline_extensions.sql`: `postgis` e `citext`. Nenhuma tabela de domínio ainda (entram com cada módulo).
- Imagem própria `infrastructure/docker/postgis` (PostgreSQL 18 + PostGIS 3.7.0 do PGDG), porque `postgis/postgis`
  só publica amd64 (rodaria emulada no M5). A mesma imagem é usada no compose, no Testcontainers e no CI.
- `docker-compose.yml` de dev: porta do host **5433** (a 5432 já é usada por outro container local do PO,
  `imori_postgres`, que não foi tocado), bind só em 127.0.0.1, healthcheck.
- Workflow `.github/workflows/backend-ci.yml`: checkout v7, setup-java v6 (Temurin 21, cache Maven),
  `./mvnw -B -ntp verify`, `permissions: contents: read`, filtro por caminhos, timeout.

**Arquivos criados:** `services/backend/{pom.xml,mvnw,mvnw.cmd,.mvn/wrapper/maven-wrapper.properties,.gitattributes}`;
`src/main/java/br/dev/deliveryintelligence/{BackendApplication.java,platform/package-info.java,platform/security/SecurityConfiguration.java}`;
`src/main/resources/{application.yml,application-prod.yml,db/migration/V1__baseline_extensions.sql}`;
`src/test/java/br/dev/deliveryintelligence/{TestcontainersConfiguration,TestBackendApplication,ModularityTests,DatabaseMigrationIT}.java`;
`src/test/java/.../platform/security/{SecurityConfigurationIT,ProdProfileIT}.java`;
`infrastructure/docker/postgis/Dockerfile`; `docker-compose.yml`; `.github/workflows/backend-ci.yml`.

**Arquivos modificados:** `CLAUDE.md` (estado, comandos, versões), `README.md`, `CHANGELOG.md`, `.env.example`
(`POSTGRES_HOST_PORT`), `docs/adr/*` (status Aceita), `docs/BACKLOG.md` (US-101), `docs/architecture/ARCHITECTURE.md` (§7.1),
`docs/handoff/PROJECT_CONTEXT.md`. Handoff da Fase 0 movido para `SESSION_2026-12-12_FASE0.md`.

**Decisões técnicas:**
1. Spring Modulith 2.2.0 GA em vez do milestone sugerido; sem módulos de eventos/JPA/observabilidade até haver uso.
2. Imagem PostGIS própria multi-arch (motivo: desempenho no Apple Silicon e paridade dev/test/CI).
3. Porta 5433 configurável para o Postgres de dev.
4. Testes `*IT` no failsafe (precisam de Docker); `*Test(s)` no surefire.
5. Swagger/OpenAPI público em dev, **desligado em prod**.
6. Nenhum módulo de domínio vazio criado.

**Alternativas consideradas:** imagem `postgis/postgis` emulada; imagens multi-arch de terceiros (rejeitadas por
procedência); `postgres:latest` sem PostGIS (insuficiente); ArchUnit puro (Modulith já cobre e gera documentação).

**MCPs utilizados:** Context7 — Spring Modulith (`ApplicationModules.of(...).verify()`), Testcontainers 2.x
(`org.testcontainers.postgresql.PostgreSQLContainer`, `ImageFromDockerfile`), Spring Boot 4 (`@ServiceConnection`,
starter Flyway), Spring Security 7 (stateless, `HttpStatusEntryPoint`). Maven Central e Docker Hub consultados
diretamente para versões/arquiteturas. GitHub API pública para versões das actions.

**Engenharia reversa:** não aplicada neste ciclo (nada a inspecionar). Princípio de evidência aplicado: cada
versão fixada no pom foi conferida no Maven Central.

**Testes executados:**
- `./mvnw -B verify` → **BUILD SUCCESS**: `ModularityTests` (1), `DatabaseMigrationIT` (1: Flyway V1 aplicada,
  extensões presentes, `ST_Distance` geodésica entre dois pontos de SP dentro de 500–1500 m), `SecurityConfigurationIT` (4),
  `ProdProfileIT` (2). Total 8, 0 falhas. Primeira execução ~56 s (build da imagem); seguintes ~3 s por classe IT.
- Smoke manual: `docker compose up -d --wait postgres` + `./mvnw spring-boot:run` → Flyway migrou para v1;
  `/actuator/health` 200 `UP`; `/api/v1/routes` 401; `/v3/api-docs` 200; `/actuator/env` 401. App e banco parados ao final.

**Estado atual:** backend sobe, conecta no PostGIS, aplica migrações e nega tudo exceto health/docs.
**Não há funcionalidade de negócio.** O workflow de CI **nunca rodou** (não existe repositório remoto). Nada foi commitado.

**Problemas encontrados:**
- O Spring Boot ainda cria um usuário em memória e loga "generated security password" (inútil, pois Basic/form estão
  desligados). Some quando o módulo identity definir a autenticação. Baixo risco, mas ruído no log.
- `CREATE EXTENSION postgis` exige privilégio elevado: em produção, criar extensões com papel administrativo e rodar a app
  com papel sem superusuário (registrado em ARCHITECTURE §7.1).
- Metadados do Initializr defasados (sugeria milestone) — lição: sempre conferir versões no Maven Central.

**Decisões pendentes:**
1. Criar repositório remoto (privado) para o CI rodar e o GitHub MCP funcionar — ação externa do PO.
2. Autorizar o primeiro commit local (Conventional Commits) — nada foi commitado ainda.
3. Ciclo 2 (identity): confirmar Argon2id como hash padrão (ADR-0007 permite Argon2id ou bcrypt) e o mecanismo de
   rate limiting (in-memory no MVP, ex.: Bucket4j, a avaliar via Context7) — decisão técnica minha, salvo objeção.

**Próxima etapa sugerida:** Ciclo 2 — módulo `identity` (US-201 a US-205): tabelas `app_user`, `refresh_token`,
`password_reset_token`; registro, login, refresh rotativo com detecção de reuso, logout/logout-all, rate limit,
validação de JWT via resource server; testes de segurança. Não iniciado.

**Contexto técnico para revisão:** `services/backend/pom.xml`; `platform/security/SecurityConfiguration.java`;
`src/test/.../TestcontainersConfiguration.java`; `infrastructure/docker/postgis/Dockerfile`; `.github/workflows/backend-ci.yml`.
