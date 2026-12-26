# App mobile — Delivery Intelligence (nome interno provisório)

Flutter para Android e iOS (ADR-0006). Conta, ajustes, entrada de endereços, leitura de etiqueta e
conferência das paradas. Identidade visual provisória; sem banco local ainda. O que está pronto: README da raiz.

## Versões

| Item | Versão | Observação |
|---|---|---|
| Flutter / Dart | 3.50.3 / 3.14.3 | `~/development/flutter` (clone oficial, canal stable) |
| flutter_riverpod | ^3.5.0 | providers sem geração de código |
| dio | ^5.11.1 | HTTP + interceptors |
| flutter_secure_storage | ^11.2.0 | Keychain / Keystore; Android minSdk 23+ |
| maplibre_gl | 0.28.1 exato | mapa do ajuste do ponto; exige iOS 15.5; localização removida no manifesto Android |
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

## Mapa do ajuste (opcional, só em `dev`)

Sem chave, "Ajustar no mapa" não aparece e o resto funciona igual. Para ligar, copie o modelo e escreva a chave de
desenvolvimento da Stadia Maps no arquivo, que o Git ignora:

```bash
cp config/map.example.json config/map.local.json
```

```bash
flutter run --dart-define-from-file=config/dev.json --dart-define-from-file=config/map.local.json
```

| Variável | Para quê |
|---|---|
| `STADIA_API_KEY` | chave de desenvolvimento; recusada fora de `dev`. No aparelho é extraível: não use chave de produção |
| `MAP_BASE_URL` | opcional: servidor de mapa local para testes |

**Celular Android por USB:** ligue o backend só para o próprio Mac (em `services/backend`), libere o acesso pelo cabo e use a
configuração de `localhost`:

```bash
SERVER_ADDRESS=127.0.0.1 ./mvnw spring-boot:run
```

```bash
adb reverse tcp:8080 tcp:8080
```

```bash
flutter run --dart-define-from-file=config/dev-ios.json --dart-define-from-file=config/map.local.json
```

**iPhone na mesma rede Wi-Fi (ADR-0012):** backend com `SERVER_ADDRESS=127.0.0.1` e o proxy temporário, com `D` numa pasta fora do
repositório. O proxy só atende o IP do celular e fecha sozinho. O build é de depuração, com `--dart-define-from-file=D/app.json`.

```bash
scripts/dev-https-proxy.py cert --dir D --listen IP_DO_MAC
```

```bash
scripts/dev-https-proxy.py serve --dir D --listen IP_DO_MAC --client IP_DO_IPHONE
```

A equipe Apple vai em `ios/Flutter/Local.xcconfig` (`DEVELOPMENT_TEAM = …`), ignorado pelo Git.

**Roteiro da validação física (014-B.2), só com endereços de teste:** ajustar a segunda de duas entregas e conferir que a
primeira não mudou; arrastar e aproximar sem escolher; escolher; cancelar; toque duplo; desligar a rede antes e durante;
tentar de novo; crédito visível; claro e escuro; texto 200%; animação reduzida; leitor de tela. Anotar aparelho, sistema,
tempo até o mapa ficar utilizável e créditos gastos no painel da Stadia.

**Destino da chave do mapa** (chave fictícia, dois servidores dentro do aparelho; Android e iOS):

```bash
flutter test integration_test/map_key_scope_test.dart -d ID_DO_APARELHO
```

## Testes e verificações

```bash
flutter analyze && flutter test --exclude-tags backend
flutter test --tags golden --update-goldens          # após mudar o visual de um componente (gerar no macOS)
flutter test tool/render_brand_mark_test.dart        # após mudar a marca: regenera a splash do iOS
```

Ferramentas de desenvolvimento (só no ambiente `dev`, nunca em release): na tela de entrada, **Ferramentas de
desenvolvimento** → catálogo de componentes e diagnóstico do servidor.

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
  app/                      bootstrap, MaterialApp (temas, pt-BR), router (go_router) e routes
  core/
    config/                 AppConfig validado (devToolsEnabled só em dev e fora de release)
    design/                 design system: tokens, temas e componentes (docs/architecture/DESIGN_SYSTEM.md)
    api/                    providers (Dio, DeliveryApi) + generated/ (swagger_parser; não formatar à mão)
    network/                ApiFailure (RFC 9457), repetição segura, log HTTP, Idempotency-Key
    session/                TokenStore com geração, AuthInterceptor (refresh único) e AppSession (estados)
    logging/                AppLogger com mascaramento
  features/
    start/                  primeiro frame (igual à splash) e recuperação de falha
    welcome/                entrada sem sessão (login no 3.1.3)
    account/                destino provisório com sessão (Home no 3.2.1) e logout
    dev_tools/              catálogo de componentes (só dev)
    diagnostics/            diagnóstico do servidor (só dev)
  l10n/app_pt.arb           textos em português
tool/render_brand_mark_test.dart   gera a LaunchImage do iOS a partir do desenho da marca
```
