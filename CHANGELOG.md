# Changelog

Formato baseado em [Keep a Changelog](https://keepachangelog.com/pt-BR/1.1.0/).
Versionamento semântico será adotado a partir da primeira release.

## [Unreleased]
### Added
- Fase 1 / ciclo 1: scaffold do backend (Spring Boot 4.2.0, Java 21, Maven Wrapper), Spring Modulith 2.2.0
  com teste de fronteiras, Flyway V1 (postgis, citext), segurança stateless negar-por-padrão (401 sem
  desafio Basic), Actuator health/info, springdoc (desligado no perfil `prod`), imagem PostgreSQL 18 +
  PostGIS 3.7 multi-arch, docker-compose de dev (porta 5433), Testcontainers, workflow GitHub Actions.
### Changed
- ADRs 0001–0008 aprovadas pelo PO (status Aceita).
- Fase 0: documentação fundamental (visão, PRD, arquitetura, modelo de dados, custos,
  threat model, LGPD, ADRs 0001–0008, roadmap, backlog, contratos de API, handoff).
- `.mcp.json` com GitHub MCP remoto em modo somente leitura (requer token do usuário).
- `CLAUDE.md`, `.gitignore`, `.env.example`.
