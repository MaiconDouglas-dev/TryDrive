# App mobile — Delivery Intelligence (nome interno provisório)

Flutter para Android e iOS (ADR-0006). Ciclo 3.1.1: só a **fundação técnica** — configuração por ambiente,
rede, sessão, erros, log seguro, cliente gerado da API e uma tela técnica temporária. Sem telas de produto,
sem identidade visual definitiva, sem mapas e sem banco local ainda.

## Versões

| Item | Versão | Observação |
|---|---|---|
| Flutter / Dart | 3.50.3 / 3.14.3 | `~/development/flutter` (clone oficial, canal stable) |
| flutter_riverpod | ^3.5.0 | providers sem geração de código |
| dio | ^5.11.1 | HTTP + interceptors |
| flutter_secure_storage | ^11.2.0 | Keychain / Keystore; Android minSdk 23+ |
| swagger_parser (dev) | 2.4.0 exato | gera o cliente da API |

Drift/SQLite entra no ciclo da execução offline (3.4), não agora.

## Rodar

Pré-requisitos: backend no ar (`services/backend`, ver README raiz) e um emulador (o projeto usa `trydrive_api37`).

```bash
export PATH="$HOME/development/flutter/bin:$PATH"
```

```bash
cd apps/mobile && flutter pub get
```

Android (o emulador fala com o Mac por `10.0.2.2`):

```bash
flutter run --dart-define-from-file=config/dev.json
```

iOS Simulator (testado no iPhone 18 Pro, iOS 27.3; o iOS já permite `http://localhost`, sem exceção de ATS):

```bash
flutter run --dart-define-from-file=config/dev-ios.json
```

| Arquivo | Ambiente | API |
|---|---|---|
| `config/dev.json` | dev | `http://10.0.2.2:8080` (emulador Android) |
| `config/dev-ios.json` | dev | `http://localhost:8080` (simulador iOS) |
| `config/staging.json` | staging | placeholder `https://staging.api.invalid` |
| `config/prod.json` | prod | placeholder `https://api.invalid` |

Nenhum arquivo de configuração contém segredo. `AppConfig` recusa HTTP fora de `dev` e, em `dev`, só aceita HTTP para
host local; o Android libera HTTP apenas no build de debug (`src/debug/res/xml/network_security_config.xml`).

## Testes e verificações

```bash
flutter analyze && flutter test --exclude-tags backend
```

Contra o backend local real (cria um usuário sintético `@example.test` a cada execução):

```bash
flutter test --tags backend --dart-define=BACKEND_URL=http://localhost:8080 test/integration
```

## Cliente da API (gerado)

`lib/core/api/generated` vem de [`docs/api/openapi.json`](../../docs/api/openapi.json), que o backend gera
(`OpenApiExportIT`). **Não editar à mão.** Depois de mudar a API, exporte o contrato e regenere:

```bash
cd services/backend && ./mvnw -B verify -Dit.test=OpenApiExportIT -Dtest=NoSuchTest -Dsurefire.failIfNoSpecifiedTests=false -Dopenapi.export=true
```

```bash
apps/mobile/tool/generate_api.sh
```

O CI `mobile-ci` falha se o código gerado estiver desatualizado em relação ao contrato.

## Estrutura

```
lib/
  main.dart                 lê o ambiente (--dart-define-from-file) e chama bootstrap
  app/                      bootstrap (erros globais, ProviderScope) e MaterialApp pt-BR
  core/
    config/                 AppConfig validado
    api/                    providers (Dio, DeliveryApi) + generated/ (swagger_parser)
    network/                ApiFailure (RFC 9457), repetição segura, log HTTP, Idempotency-Key
    session/                TokenStore (secure storage) e AuthInterceptor (refresh único)
    logging/                AppLogger com mascaramento
  features/diagnostics/     tela técnica temporária (GET /actuator/health)
  l10n/app_pt.arb           textos em português
```
