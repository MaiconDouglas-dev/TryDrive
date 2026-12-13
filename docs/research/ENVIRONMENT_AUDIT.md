# Auditoria do Ambiente de Desenvolvimento

_Executada em 2026-12-12 (somente leitura)._

## Máquina
| Item | Resultado |
|---|---|
| SO | macOS 27.3 (build 26C60) |
| CPU / arquitetura | Apple M5 / arm64 |
| RAM | 16 GB |

## Ferramentas
| Ferramenta | Status | Versão / observação |
|---|---|---|
| Java | ✅ | Temurin 21.0.12.1 LTS |
| Maven | ❌ não instalado | Usaremos **Maven Wrapper** (`./mvnw`) — não exige instalação global |
| Gradle | ❌ | não necessário |
| Git | ✅ | 2.54.0 |
| GitHub CLI | ✅ | 2.103.3, autenticado (escopos `repo`, `read:org`, `gist` — amplos; não usados para escrita) |
| Docker | ⚠️ instalado, **daemon parado** | Docker 29.7.2, Compose v5.5.1 — abrir Docker Desktop antes da Fase 1 |
| Node.js | ✅ | 24.22.2 (via fnm) |
| Flutter / Dart | ❌ não instalado | Estável atual: Flutter 3.50.3 / Dart 3.14.3 (2026-12-10) — instalar na Fase 3 |
| Android SDK | ✅ | `/opt/homebrew/share/android-commandlinetools` (platform-tools, build-tools, emulator, system-images) |
| Xcode | ✅ | 27.2 (27B52) |
| psql | ❌ | não necessário (Postgres em container) |
| Claude Code | ✅ | 2.1.308 |

## Versões de referência consultadas (Maven Central / fontes oficiais, 2026-12-12)
| Componente | Última estável | Nota |
|---|---|---|
| Spring Boot | 4.2.0 | Escolha final no scaffold (ADR-0002) após checar compatibilidade de Modulith/springdoc |
| Google OR-Tools Java | 9.15.6755 | Existe `ortools-darwin-aarch64` 9.15 (Mac M5 ok). 10.0.0-rc1 disponível — **não** usar RC |
| Flyway | 13.14.0 | gerenciado pelo BOM do Spring Boot preferencialmente |
| Testcontainers | 2.0.5 | |
| Hibernate Spatial | 7.4.18.Final (7.x estável) | 8.0 ainda beta/CR; usar a versão do BOM |
| OSRM | v26.11.0 | |
| Valhalla | 3.9.3 | alternativa |
| GraphHopper | 11.1 | alternativa (Apache-2.0) |

## MCPs e skills
Ver `docs/tooling/MCP_SETUP.md`.
