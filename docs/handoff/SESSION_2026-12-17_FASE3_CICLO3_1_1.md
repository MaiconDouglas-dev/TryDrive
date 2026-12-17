# Última sessão — 2026-12-17 (Fase 3, ciclo 3.1.1: CTO REVIEW 007 — Mobile Foundation)

_Contexto: [`PROJECT_CONTEXT.md`](PROJECT_CONTEXT.md) · Plano mobile: [`MOBILE_IMPLEMENTATION_PLAN.md`](../architecture/MOBILE_IMPLEMENTATION_PLAN.md) ·
App: [`apps/mobile/README.md`](../../apps/mobile/README.md) · Handoff anterior: [ciclo 2.5.7](SESSION_2026-12-16_FASE2_CICLO2_5_7.md)._

# HANDOFF — CHATGPT CTO

**Projeto:** Delivery Intelligence (nome interno) · repositório `MaiconDouglas-dev/TryDrive`
**Fase atual:** 3 — Mobile MVP, ciclo 3.1.1 (Mobile Foundation). Fase 2 encerrada tecnicamente pela CTO REVIEW 007.
**Branch:** `feat/mobile-foundation`, a partir de `main` `3c7c2b1`. Commits locais, **sem push** (aguarda o PO).
**Objetivo:** fundação Flutter testável e segura, integrada ao backend, e contratos corrigidos (Missões 1–9).

## 1. Estado do ambiente (Missão 1)
| Item | Estado |
|---|---|
| macOS 27.4, Apple Silicon (arm64), 555 GB livres | ok |
| Java | Temurin 21 |
| Flutter / Dart | **instalado neste ciclo** (autorizado): 3.50.3 / 3.14.3 em `~/development/flutter`, telemetria desligada |
| Android SDK | já existia (`/opt/homebrew/share/android-commandlinetools`); o 1º build baixou Platform 35, NDK r28c e CMake 3.22.1 |
| Emulador | criado `trydrive_api37` (Android 17, arm64, imagem já presente) |
| Licenças Android | `flutter doctor` ainda acusa licenças não aceitas no sdkmanager (o Gradle aceitou as dos pacotes que baixou). Aceitar é decisão do PO: `flutter doctor --android-licenses` |
| Xcode | 27.3 instalado, **configuração inicial pendente** (`xcodebuild -checkFirstLaunchStatus` = 69; CoreSimulator ausente) |
| Simulador iOS | runtime iOS 27.3 disponível após o PO concluir `xcodebuild -runFirstLaunch` (nenhum download foi necessário) |
| CocoaPods | ausente; **não necessário**: Flutter 3.50 usa Swift Package Manager por padrão e o único plugin nativo (secure storage) tem `Package.swift` |

## 2. Problemas confirmados e corrigidos
| # | Problema | Evidência | Correção |
|---|---|---|---|
| M2.1 | `CurrentUser` aparecia como parâmetro de query obrigatório em 30 operações | `OpenApiExportIT.authenticatedUserIsNeverAParameter` falhou | springdoc ignora `CurrentUser` (`OpenApiConfiguration`) |
| M2.2/3 | `POST /optimizations` documentado 200 (real 202); `POST /imports` 200 (real 201); idem `/vehicles`, `/routes`, exclusão de memória (204) | teste por reflexão compara cada handler com o contrato | `@ApiResponse` com status, `Location` e `Retry-After` |
| M2.4/5 | Sem esquema Bearer; públicas e protegidas indistintas | teste | `bearerAuth` global; `security: []` em register/login/refresh/logout |
| M2.6 | Erros sem Problem Details; `Retry-After`/`Idempotency-Key` sem documentação | teste | schema `Problem`; 400/401/404/409 e 403/422/429/503 onde existem |
| novo | Cabeçalhos sem schema: o gerador Dart recusava o contrato | erro do swagger_parser | cabeçalhos tipados; teste cobra |
| novo | **Campos opcionais chegam como `null` explícito, mas não eram anuláveis no contrato**: o cliente gerado quebrava em `/me`, `/me/entitlements`, `/plans` | teste contra o backend real: `type 'Null' is not a subtype of 'String'` | opcional ⇒ `type: [X, "null"]` / `anyOf [$ref, null]`; teste `optionalPropertiesAcceptNull` |
| novo | Tag `Import` gera identificador inválido em Dart | geração | tag `AddressImport` |
| M3 | Reenvio idêntico (mesma `Idempotency-Key` e corpo) com aprovações, depois de a rota mudar, dava **409 `RELAXATION_OUTDATED`** em vez do pedido original | `replayOfAnAcceptedRequestWithApprovalsSurvivesARouteRevisionChange` falhou (409) | conferência de revisão das aprovações movida para depois da busca da chave. Mantido: 409 para chave com corpo diferente, 409 para aprovação velha em pedido novo, 404 para outro usuário, pedido original vira `STALE` |

## 3. Tecnologias e versões
Flutter 3.50.3 · Dart 3.14.3 · flutter_riverpod ^3.5.0 · dio ^5.11.1 · flutter_secure_storage ^11.2.0 ·
flutter_localizations (pt-BR) · **swagger_parser 2.4.0** (fixado) · mocktail ^1.0.5 · flutter_lints ^6.0.0.
Cliente gerado: comparei swagger_parser, openapi_generator (dart-dio, precisa de Java e build_runner) e
openapi-generator-cli. Escolhi swagger_parser: Dart puro, Dio nativo, DTOs sem build_runner, enums desconhecidos
preservados (`RunViewStatusUnknown`), marca de segurança por operação usada pelo interceptor. Comando:
`apps/mobile/tool/generate_api.sh`. **Drift não entrou** (sem estrutura vazia; entra no 3.4). MapLibre fica para o 3.3.

## 4. Estrutura implementada
`apps/mobile/lib`: `app/` (bootstrap, MaterialApp pt-BR) · `core/config` (AppConfig) · `core/api` (providers +
`generated/`, 116 arquivos) · `core/network` (ApiFailure, retry, log HTTP, Idempotency-Key) · `core/session` (TokenStore,
AuthInterceptor) · `core/logging` · `features/diagnostics` (tela técnica temporária) · `l10n/`. Detalhes no README do app.

**Regras de segurança (Missão 6)** — tabela completa em MOBILE_IMPLEMENTATION_PLAN §4: tokens no Keychain
(`first_unlock_this_device`) e Keystore; um único refresh para N 401 simultâneos; no máximo 1 repetição por requisição;
refresh rejeitado apaga a sessão, falha de rede não; nada de token/corpo/query/endereço em log (nenhum log em release);
repetição só em GET/HEAD ou com `Idempotency-Key`; HTTPS obrigatório fora de dev; Android sem backup e com HTTP só no
build de debug. Armazenamento offline criptografado: proposta (SQLCipher, chave no secure storage, retenção curta) em
§6.1 do plano, sem implementar.

## 5. Arquivos
- **Backend (modificados):** `platform/web/OpenApiConfiguration.java` (novo), `ImportController`, `VehicleController`,
  `RouteController`, `OptimizationController`, `AddressMemoryController`, `AuthController`, `OptimizationService`,
  `application.yml`, `OpenApiExportIT` (7 testes), `OptimizationIT` (+1), `docs/api/openapi.json` (regenerado).
- **Mobile (novos):** `apps/mobile/**` (sem `build/`, sem segredos), `.github/workflows/mobile-ci.yml`.
- **Docs:** CLAUDE.md, ROADMAP, BACKLOG (EPIC-11), CHANGELOG, PROJECT_CONTEXT, PHASE2_REVIEW §8,
  MOBILE_IMPLEMENTATION_PLAN, API_CONTRACTS, este handoff; anterior arquivado.

## 6. Testes e builds executados
| Verificação | Resultado |
|---|---|
| `./mvnw -B verify` (completo) | ✅ **287 unitários, 163 de integração**, 0 falhas; 4 ignorados (OSRM real) |
| `OpenApiExportIT` | ✅ 7/7 |
| `OptimizationIT` | ✅ 22/22 (inclui o caso da Missão 3) |
| `flutter analyze` | ✅ sem problemas |
| `flutter test --exclude-tags backend` | ✅ 31/31 (sessão, retry, falhas, config, log, cliente gerado: UUID, datas UTC, enums, opcionais nulos, 201/202/204, RFC 9457) |
| `flutter test --tags backend` contra o backend local | ✅ 3/3 (cadastro → login → refresh rotativo → refresh antigo recusado; perfil; servidor fora ⇒ falha de rede) |
| `flutter build apk --debug` | ✅ |
| Emulador Android 17 | ✅ app abre em pt-BR; "Servidor disponível." com backend no ar (GET /actuator/health 200); "Sem conexão com o servidor…" com backend parado |
| `flutter build ios --simulator --debug` | ✅ (após o desbloqueio do PO, 2026-12-17) |
| Simulador iOS (iPhone 18 Pro, iOS 27.3) | ✅ mesmas duas verificações do Android, contra `http://localhost:8080` |
| `dart format` | ✅ código escrito à mão (largura 120); gerado fica como sai do gerador |
| CI `mobile-ci` | **nunca rodou** (só roda após push) |
| OSRM real / benchmark ponta a ponta | não reexecutados: o motor não mudou neste ciclo |

## 7. Pendências e bloqueios
- ~~iOS (bloqueio)~~ resolvido: iOS validado no simulador iPhone 18 Pro (iOS 27.3) em 2026-12-17: build de debug ok, app abre em pt-BR, "Servidor disponível." com backend no ar e "Sem conexão com o servidor…" com ele parado. **Sem exceção de ATS**: o iOS já permite `http://localhost`; a segurança de rede fica a padrão. Build para aparelho físico e assinatura ficam para quando houver conta Apple Developer (decisão do PO).
- Licenças do Android SDK: aceitar via `flutter doctor --android-licenses` (decisão do PO).
- `required` no contrato: hoje só os validados por Bean Validation; campos sempre presentes aparecem como opcionais
  anuláveis (US-1108, P2).
- `applicationId`/bundle provisório `br.dev.deliveryintelligence.delivery_intelligence` — muda com o nome comercial.
- Tela de diagnóstico é temporária; sai quando as telas de auth chegarem.
- Licença comercial do CNEFE continua bloqueando produção.

## 8. Commits (locais)
`10f9858` fix(api) contrato fiel · `5cc3b55` fix(optimization) replay idempotente · `d0b3847` fix(api) contrato
consumível pelo gerador · `64c5b1f` feat(mobile) fundação · `421d5ef` ci(mobile) · + docs deste ciclo.

## 9. Prontidão para o ciclo 3.1.2
Pronto no Android: cliente tipado, sessão e erros testados contra o backend real. O 3.1.2 (telas de auth, design
system mínimo provisório, navegação) não foi iniciado. Android e iOS validados.

## 10. Decisões pendentes
1. PO: push e merge desta branch.
2. ~~iOS~~ resolvido em 2026-12-17.
3. PO: aceitar as licenças do Android SDK.
4. CTO: aprovar swagger_parser como gerador e a proposta de criptografia local (§6.1).
