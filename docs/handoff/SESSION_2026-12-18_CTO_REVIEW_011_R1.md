# HANDOFF — CHATGPT CTO · correções do ciclo 3.2.1 (CTO REVIEW 011-R1)

_Sessão de 2026-12-18 · Branch local `fix/confirmacao-rotas-3-2-1`, criada a partir da `main` em `b283181` (nenhuma
mudança posterior na `main`) · **sem push** (aguarda o PO). Handoff anterior:
`SESSION_2026-12-18_FASE3_CICLO3_2_1.md`. O ciclo 3.2.2 (câmera e OCR) **não** foi iniciado._

**Objetivo:** corrigir o fluxo de importação e confirmação de rotas do 3.2.1. Cada cenário foi reproduzido antes da
correção com um teste de regressão que falhava no código de `b283181`.

## 1. Reproduções (antes) e resultado (depois)

Arquivo: `apps/mobile/test/features/address_entry/confirmation_regression_test.dart` (17 testes, dados sintéticos).
"Antes" rodou numa worktree temporária em `b283181`, com o mesmo teste e o mesmo servidor falso; a worktree foi
removida depois.

| # | Cenário | Antes (`b283181`) | Depois |
|---|---|---|---|
| 1a | Resposta da criação de A perdida; rota B criada em outro aparelho | ❌ lote enviado a B (inferência por diferença na lista) | ✅ nada associado; nova tentativa com a mesma chave devolve A |
| 1b | Gravação tardia + falha da consulta + nova tentativa | ❌ 2 rotas | ✅ 1 rota (a gravação tardia é a mesma intenção) |
| 2a | Lista do dia com erro | ❌ "Criar rota e adicionar" habilitado sem a lista | ✅ bloqueado, com mensagem e "Tentar de novo" |
| 2b | A criada, associação falhou, pessoa escolhe "Nova rota" | ❌ lote foi para A (a escolha foi ignorada) | ✅ outra rota, com outra chave |
| 2c | Rota escolhida arquivada em outro aparelho | ❌ troca silenciosa para a outra rota do dia | ✅ "A rota escolhida não está mais disponível…", botão bloqueado |
| 2d | Virada do dia durante a conferência | ❌ passava a criar rota do dia 18 sem escolha | ✅ exige nova escolha |
| 3a | Rascunho após o sucesso, antes de qualquer toque | ❌ texto continuava no estado | ✅ vazio (texto, lote, destino, tentativa) |
| 3b | Seta / voltar nativo e nova colagem | ❌ o texto antigo reaparecia | ✅ campo vazio |
| 3b' | "Voltar ao início" | ✅ já limpava | ✅ |
| 3c | Sucesso com o app em segundo plano | ❌ texto continuava | ✅ vazio |
| 3d | Troca de conta com resposta atrasada | ✅ já coberto (geração da sessão) | ✅ e sem resultado da outra conta |
| 4a | Dois toques rápidos em "Tentar localizar de novo" | ❌ 2 pedidos | ✅ 1 pedido; botão em andamento |
| 4b | Falha e depois nova tentativa | ✅ já funcionava | ✅ |
| 4c | Descarte durante a espera | ✅ já funcionava | ✅ |
| 5a | Corrigir e tirar linhas na conferência | ❌ impossível sem criar lote novo | ✅ `PUT` no mesmo lote; 1 `POST /imports` |
| 5b | `IMPORT_LIMIT_REACHED` | ✅ mensagem e rascunho preservados | ✅ |

Saída "antes": 12 falhas, 5 aprovados. Saída "depois": 17 aprovados.

O teste antigo "timeout ao criar a rota: acha a rota criada" esperava a associação por inferência. Esse comportamento
foi retirado de propósito: o teste agora exige que nada seja associado e que o segundo toque use a mesma rota.

## 2. O que mudou

**Backend**
- `POST /routes` aceita `Idempotency-Key` opcional. A migração V18 adiciona `route.idempotency_key` e
  `request_fingerprint`, com índice único parcial `(user_id, idempotency_key)`. O código segue o padrão das transições
  de encomenda: quem perde a corrida reavalia numa transação nova.
  - Mesma chave e mesmo corpo: a mesma rota.
  - Corpo diferente: 409 `IDEMPOTENCY_KEY_REUSED`.
  - Rota da chave arquivada: 404.
  - Sem chave: nada muda para clientes antigos.
- `PUT /imports/{id}/lines/{lineNo}` aceita `text` com `FIXED`: o servidor relê a linha com o mesmo leitor da colagem e
  recalcula os problemas. Um texto ainda incompleto continua `NEEDS_REVIEW`, e o `raw` original fica guardado.
- `docs/api/openapi.json` foi exportado e o cliente Dart regenerado com `tool/generate_api.sh`. Só mudaram
  `route_client.dart` (parâmetro `idempotencyKey`) e `resolve_request.dart` (campo `text`). Nenhuma edição manual.

**App** (`address_entry_controller.dart`, `review_screen.dart`, `home_screen.dart`, repositórios, l10n)
- **Destino:** `EntryTarget` selado com dois casos, `ExistingRouteTarget(routeId)` e `NewRouteTarget(key, day)`; null
  significa "sem escolha".
  - Saíram `newRouteChoice`, `createdRouteId`, `_routesBeforeCreate` e `_routeCreatedSince`.
  - Escolher "Nova rota" a partir de outro destino gera uma chave nova; repetir a mesma escolha mantém a chave.
- **Criação da rota:**
  - Criada, a rota vira `ExistingRouteTarget`, e uma nova tentativa usa A.
  - Sem resposta (timeout, rede, 5xx): o destino e a chave ficam, e aparece "Não deu para confirmar se a rota foi
    criada. Toque de novo: a mesma rota será usada, sem duplicar.".
  - 404 ou `IDEMPOTENCY_KEY_REUSED`: o destino é esquecido e a pessoa escolhe de novo.
- **Tela de confirmação:**
  - Lista carregando ou com erro: confirmação bloqueada, com "Tentar de novo".
  - Destino que deixou de valer (rota fora da lista, outro dia): mensagem e botão bloqueado.
  - Sem escolha explícita, o que aparece marcado (lista vazia → nova; uma rota só → ela) é gravado como escolha no
    toque, antes de confirmar.
- **Sucesso:** o controlador troca o estado inteiro por `AddressEntryState(phase: done, outcome: …)`. A limpeza não
  depende mais do botão.
- **Localização:** `retryGeocoding` com `retryingLocate`: um pedido por vez, e a resposta só vale para o mesmo lote e a
  mesma etapa.
- **Correção no mesmo lote:** `lineNos` liga cada linha do rascunho à `lineNo` do lote.
  - Tocar numa linha da conferência abre o diálogo de edição. Texto novo → `FIXED` + `text`; "Remover" → `IGNORED`
    (a linha continua guardada no servidor).
  - O rascunho acompanha a mudança, a versão do lote protege contra edição concorrente, e linhas `IGNORED` saem da
    lista.
  - "Corrigir no texto" (editar tudo ou acrescentar linhas) continua criando lote novo.

## 3. Evidências (executadas nesta sessão)

| Verificação | Resultado |
|---|---|
| `flutter analyze` | sem problemas |
| `dart format --set-exit-if-changed` (caminhos do CI) | 0 mudanças |
| `flutter test --exclude-tags backend` | **270 aprovados** (253 + 17 novos) |
| Contrato contra o backend local (V18 aplicada) | **8 aprovados**; o novo cobre chave repetida, outra intenção, `IDEMPOTENCY_KEY_REUSED`, correção por texto e `IGNORED` no mesmo lote, e commit com 2 encomendas |
| `RouteIT` / `ImportIT` / `OpenApiExportIT` / `ModularityTests` (direcionados) | 13 / 10 / 7 / 1, sem falhas; inclui 8 criações simultâneas com a mesma chave → 1 rota |
| `./mvnw -B verify` (suíte completa) | exit 0 · **291 unitários (2 ignorados) + 198 de integração (4 ignorados: dependem do OSRM real), 0 falhas** |
| `flutter build apk --debug` / `flutter build ios --simulator --debug` | ✅ / ✅ |
| Aparelho ou simulador | **não executado** neste ciclo; nenhuma evidência de dispositivo é declarada |

Context7 não carregou nesta sessão (falha do servidor MCP) e não foi usado. Nenhuma API nova de biblioteca foi
introduzida: só os padrões já presentes no código (Riverpod, Dio e Spring `TransactionTemplate`).

## 4. Pendências e riscos

- **US-1209 (decisão do PO):** o limite é de 20 lotes abertos e a limpeza programada vem desligada. Editar o texto
  inteiro ou acrescentar linhas ainda cria lote novo. Falta definir o prazo de expiração ou um descarte explícito do
  lote pelo app. Nada foi expurgado, nenhuma cota mudou e nada foi apagado.
- O commit do lote continua sem chave de idempotência. A reconciliação por `committedRouteId` foi mantida.
- Uma linha corrigida por texto é relida pelo leitor do servidor. Se o texto mudar o pedido (`Pedido:`), a duplicidade é
  recalculada no lote.
- As pendências anteriores do PO seguem: aceite da ADR-0010, fonte de CEP (US-1205), credenciais Google/Apple, provedor
  de e-mail, domínio, textos jurídicos e licença do CNEFE.

## 5. Commits locais (branch `fix/confirmacao-rotas-3-2-1`, sem push)

| Commit | Conteúdo |
|---|---|
| `dee6821` | `feat(backend)`: `Idempotency-Key` em `POST /routes` (V18), `text` em `PUT /imports/{id}/lines/{n}`, ITs, `openapi.json`, cliente Dart regenerado |
| `e1af2a3` | `fix(mobile)`: controlador, conferência, Home, repositórios, mensagens, 17 testes de regressão, contrato novo |
| `docs: correções 3.2.1…` | este handoff, README, CHANGELOG, backlog (US-1207/1208/1209), roadmap, contratos, modelo de dados, contexto |

## 6. Próxima ação

Revisão do CTO destas correções. Push e merge só com autorização do PO. O 3.2.2 (câmera e OCR) aguarda essa revisão.
