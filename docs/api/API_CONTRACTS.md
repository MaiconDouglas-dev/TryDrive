# Contratos iniciais da API (rascunho v0)

_2026-12-12 · Base: `/api/v1` · JSON · Auth: `Authorization: Bearer <access>` exceto `/auth/*`.
O OpenAPI definitivo será gerado pelo springdoc a partir do código (Fase 1); este é o contrato-alvo._

## Convenções
- IDs UUID. Datas ISO-8601 UTC; `serviceDate` é data local.
- Dinheiro em centavos (`*Cents`), distâncias em metros (`*M`), durações em segundos (`*S`).
- Erros: RFC 9457 `application/problem+json` com `code` estável (ex.: `INVALID_TRANSITION`, `ENTITLEMENT_EXCEEDED`).
  Erros de framework também têm `code`: `MALFORMED_REQUEST` (JSON inválido, enum desconhecido), `VALIDATION_FAILED`
  (+ `field` e `errors:[{field,message}]`), `INVALID_PARAMETER` (+ `field`), `NOT_FOUND`, `METHOD_NOT_ALLOWED`,
  `UNSUPPORTED_MEDIA_TYPE`, `INTERNAL_ERROR`. Respostas nunca ecoam o valor enviado.
- Recurso de outro usuário ⇒ **404**. Conflito de versão ⇒ 409 (`If-Match`/`version`).
- Mutações vindas do app offline aceitam `Idempotency-Key`.
- Paginação por cursor: `?limit=&cursor=`.

### Regras do contrato gerado (`openapi.json`, ciclo 3.1.1)
O arquivo é gerado do código (`OpenApiExportIT`) e consumido pelo cliente Dart; o teste cobra estas regras:
- O usuário autenticado vem do token; **nunca** é parâmetro.
- Segurança global `bearerAuth` (HTTP Bearer, JWT); públicas (`security: []`): `POST /auth/register|login|refresh|logout`.
- Sucesso com o status real: 201 + `Location` (`/imports`, `/vehicles`, `/routes`, `/auth/register`), 202 + `Location`
  + `Retry-After` (`/routes/{routeId}/optimizations`), 204 (logout, exclusões).
- Erros: `application/problem+json` com o schema `Problem` (`status` e `code` obrigatórios). Toda operação protegida
  declara 401; 403/422/429/503 só onde os serviços os produzem; 429/503 com `Retry-After`.
- Campo não obrigatório é **opcional e anulável** (`type: [X, "null"]`): o servidor envia `null` explícito.
  O cliente Dart trata `null` em enum como ausente (pós-processamento em `tool/generate_api.sh`, ciclo 3.1.4).
  Obrigatórios de entrada (Bean Validation) continuam obrigatórios.
- `operationId` = funcionalidade + método (`optimizationCreate`), uma tag por controller (`Import` → `AddressImport`).

## Auth
| Método | Caminho | Corpo → Resposta |
|---|---|---|
| POST | `/auth/register` ✅ | `{email,password}` → 201 `{userId}` |
| POST | `/auth/login` ✅ | `{email,password,deviceLabel?,platform?}` → 200 `TokenResponse` (`platform`: `ANDROID`/`IOS`/`OTHER`, 3.1.4) |
| POST | `/auth/refresh` ✅ | `{refreshToken}` → 200 `TokenResponse` (rotação) |
| POST | `/auth/logout` ✅ | `{refreshToken}` → 204 (idempotente) |
| POST | `/auth/logout-all` ✅ | Bearer → 204 (revoga todas as sessões do usuário; access tokens param de valer na hora, 3.1.4) |
| POST | `/auth/password/forgot` ✅ 3.1.3 | `{email}` → 202 igual para qualquer e-mail; 429 por IP; **503 `PASSWORD_RESET_UNAVAILABLE`** sem provedor de e-mail (produção hoje) |
| POST | `/auth/password/reset` ✅ 3.1.3 | `{token,newPassword}` → 204; 400 `RESET_TOKEN_INVALID` (inválido/usado) ou `RESET_TOKEN_EXPIRED`; 400 `WEAK_PASSWORD` (não gasta o token); revoga todas as sessões |
| POST | `/auth/federated/nonce` ✅ 3.1.3 | → 201 `{nonce, expiresAt}` (uso único, 10 min) |
| POST | `/auth/federated/google` ✅ 3.1.3 | `{idToken, nonce?, deviceLabel?}` → 200 `TokenResponse`; 401 `FEDERATED_TOKEN_INVALID`; 400 `FEDERATED_EMAIL_REQUIRED`; 409 `FEDERATED_ACCOUNT_EXISTS` (e-mail já cadastrado: **sem vínculo automático**); 503 `FEDERATED_PROVIDER_UNAVAILABLE` (sem client ID) |
| POST | `/auth/federated/apple` ✅ 3.1.3 | igual ao Google; `nonce` **obrigatório** (o do `/federated/nonce`; o token traz o SHA-256 dele) |

Login social e recuperação: ADR-0009 (proposta). Todos públicos (sem Bearer) e no `ApiSecuritySweepIT`. Conta criada
pelo login social não tem senha: login por senha responde `INVALID_CREDENTIALS`; "Esqueci minha senha" define uma.

✅ implementado no ciclo 2 · ⏳ planejado. `displayName` e verificação de e-mail foram adiados (perfil no ciclo 3;
verificação depende do provedor de e-mail).

`TokenResponse`: `{tokenType:"Bearer", accessToken, expiresIn (s), refreshToken, refreshTokenExpiresAt}`.
- **Access token:** JWT RS256, 15 min, header `kid`, claims `iss, sub (userId), sid (sessão), iat, exp, jti`. Sem
  e-mail ou outro dado pessoal. Desde o ciclo 3.1.4 (ADR-0010) cada requisição confere se a sessão `sid` está ativa e
  a conta `ACTIVE`; token sem `sid` é recusado (401).
- **Refresh token:** opaco (32 bytes aleatórios, base64url, 43 caracteres), 30 dias; o banco guarda só o SHA-256.
  Cada uso gera um novo e invalida o anterior. Reapresentar um token já trocado revoga a família inteira (todas as
  sessões daquele login), e o usuário precisa entrar de novo.
- **Logout, sair de todos, redefinir/trocar senha, encerrar aparelho, conta desativada ou excluída:** o access token
  já emitido para de valer **na próxima requisição** (ADR-0010; substitui a janela de 15 min da ADR-0007).

| Erro | HTTP | `code` |
|---|---|---|
| E-mail malformado | 400 | `INVALID_EMAIL` |
| Senha fraca (`reason`: `TOO_SHORT`, `TOO_LONG`, `TOO_COMMON`, `SAME_AS_EMAIL`) | 400 | `WEAK_PASSWORD` |
| Corpo inválido (Bean Validation) | 400 | — |
| E-mail já cadastrado | 409 | `EMAIL_UNAVAILABLE` |
| E-mail/senha errados ou conta desativada (mesma resposta) | 401 | `INVALID_CREDENTIALS` |
| Refresh inválido, expirado, revogado ou reutilizado | 401 | `INVALID_REFRESH_TOKEN` |
| Sem Bearer / Bearer inválido | 401 + `WWW-Authenticate: Bearer` | — |
| 5 falhas de login na conta em 15 min, ou 30 req/min por IP em `/auth/*` | 429 + `Retry-After` | `RATE_LIMITED` |

## Conta, sessões e privacidade (ciclo 3.1.4 ✅ — ADR-0010)
Todos com Bearer e escopo do próprio usuário (`ApiSecuritySweepIT`). 🔒 = exige identidade confirmada há ≤ 5 min
(`di.identity.recent-auth-window`); sem isso, **403 `REAUTHENTICATION_REQUIRED`**.

| Método | Caminho | Corpo → Resposta |
|---|---|---|
| GET | `/account` | → `{id, email, createdAt, emailVerified, hasPassword}` |
| POST | `/account/reauthenticate` | `{password}` → 204; 401 `INVALID_CREDENTIALS`; 429 por conta |
| POST | `/account/reauthenticate/{google\|apple}` | `{idToken, nonce?}` (provedor **vinculado**) → 204 |
| POST | `/account/password` | `{currentPassword, newPassword}` → 204, encerra as **outras** sessões; 401 senha atual errada; 400 `WEAK_PASSWORD`; 409 `PASSWORD_NOT_SET` / `PASSWORD_UNCHANGED` |
| GET | `/account/sessions` | → `[{id, deviceLabel, platform, createdAt, lastSeenAt, current}]` (sem tokens) |
| DELETE | `/account/sessions/{id}` | → 204 (idempotente se já encerrada); 404 inexistente **ou de outro usuário** |
| POST | `/account/sessions/revoke-others` | → 200 `{revoked}`; a sessão atual continua |
| GET | `/account/sign-in-methods` | → `{password, linked:[{provider, linkedAt, lastLoginAt, privateRelayEmail}], available:[GOOGLE\|APPLE]}` |
| POST | `/account/sign-in-methods/{provider}` 🔒 | `{idToken, nonce?}` → 204 (idempotente se já desta conta); 409 `IDENTITY_IN_USE` (de outra conta) / `PROVIDER_ALREADY_LINKED`; **nunca** vincula por e-mail igual |
| POST | `/account/sign-in-methods/{provider}/unlink` 🔒 | `{appleAuthorizationCode?}` → 200 `{appleRevocation}`; 404 não vinculado; 409 `LAST_SIGN_IN_METHOD` |
| POST | `/account/export` 🔒 | → 200 JSON (`Content-Disposition: attachment; filename="trydrive-meus-dados.json"`, `Cache-Control: no-store`) |
| POST | `/account/deletion` 🔒 | `{confirmation:"EXCLUIR", appleAuthorizationCode?}` → 202 `{status: COMPLETED\|PENDING, requestedAt, purgeAfter, completedAt?, appleRevocation}`; 400 confirmação errada |

`appleRevocation`: `NOT_APPLICABLE` (sem Apple), `REVOKED`, `NOT_CONFIGURED` (sem chave `.p8` no servidor — o app
orienta a revogação manual), `FAILED`. A exclusão **nunca** é bloqueada por isso.

**Exportação** (`format: "trydrive.personal-data-export"`, `formatVersion: 1`, `generatedAt`): `account` (id, e-mail,
criação, e-mail verificado, tem senha, métodos de acesso sem identificador do provedor, sessões ativas sem tokens), `data.profile`, `data.vehicles`, `data.subscriptions`, `data.routes` (rotas com
contagens de paradas/encomendas/entregues), `data.imports` (metadados dos lotes), `notIncluded` (o que ficou de fora e
`thirdPartyRecordCounts`: paradas, encomendas, eventos de entrega, linhas de importação, memórias de endereço).
Nunca inclui senha/hash, tokens, credenciais de provedor, segredos, dados de outros usuários nem conteúdo de
destinatários.

## Usuário e veículos
| Método | Caminho | Corpo → Resposta |
|---|---|---|
| GET ✅ | `/me` | → `Profile` (padrões com `version: null` se nunca salvo) |
| PUT ✅ | `/me` | `Profile` completo (+ `version` opcional) → `Profile` |
| DELETE ⏳ | `/me` | exclusão de conta (assíncrona) — ciclo de LGPD |
| GET ✅ | `/me/entitlements` | `{plan:{code,name}, source: DEFAULT|SUBSCRIPTION, validUntil, entitlements:{"route.max_stops":20, "import.csv":false, ...}}` |
| GET ✅ | `/plans` | catálogo ativo: `[{code, name, price:{cents,currency,period}|null, entitlements}]` |
| GET ✅ | `/vehicles` | → `Vehicle[]` ativos, em ordem de criação |
| POST ✅ | `/vehicles` | `VehicleInput` → 201 `Vehicle` + `Location` |
| GET ✅ | `/vehicles/{id}` | → `Vehicle` |
| PUT ✅ | `/vehicles/{id}` | `VehicleInput` completo (+ `version` opcional) → `Vehicle` |
| DELETE ✅ | `/vehicles/{id}` | → 204 (arquiva; some das listagens, fica para o histórico de rotas) |

**PUT em vez de PATCH (mudança do ciclo 3):** o app sempre tem o objeto inteiro, e substituir tudo evita a
ambiguidade entre "campo ausente" e "campo apagado". Campo opcional omitido ou `null` = sem valor.

`Profile`: `{displayName?, baseCity?, platforms: [MERCADO_LIVRE|SHOPEE|AMAZON|CARRIER|OWN_ECOMMERCE|OTHER],
navApp: GOOGLE_MAPS|WAZE|APPLE_MAPS|ASK, locale: pt-BR|en-US|es, theme: SYSTEM|LIGHT|DARK,
defaultServiceTimeS (0–3600, padrão 120), version}`. O e-mail não está aqui (pertence ao módulo identity).

`VehicleInput`: `{type: MOTORCYCLE|CAR|UTILITY|VAN|OTHER, name (1–60), fuelType: GASOLINE|ETHANOL|FLEX|DIESEL|CNG|ELECTRIC|OTHER,
consumptionKmPerUnit? (0–200, 2 casas), fuelPriceCents? (1–50000, por unidade), costPerKmOverrideCents? (2 casas),
capacityVolumeL? (1–100000), capacityWeightKg? (1–50000)}`.

`Vehicle` = `VehicleInput` + `{id, energyUnit: LITER|CUBIC_METER|KWH|UNIT, costPerKm: {cents, source}, routingProfile: "car",
warnings[], createdAt, version}`.
- `costPerKm.source`: `OVERRIDE` (valor do usuário, pode incluir manutenção), `FUEL_ONLY` (preço ÷ consumo, só
  combustível) ou `UNKNOWN` (`cents: null`). `cents` tem 2 casas decimais: é uma taxa, não um valor cobrado.
- `warnings`: `MOTORCYCLE_ROUTED_AS_CAR` (sem perfil de moto até haver dados, PRD RF-03), `COST_PER_KM_UNKNOWN`.

| Erro | HTTP | `code` |
|---|---|---|
| Valor fora da faixa / obrigatório ausente | 400 | `VALIDATION_FAILED` + `field` |
| Enum desconhecido, JSON inválido, id não-UUID | 400 | — |
| Recurso inexistente **ou de outro usuário** (mesma resposta) | 404 | `NOT_FOUND` |
| `version` diferente da atual, ou gravação simultânea | 409 | `VERSION_CONFLICT` |
| Mais de 20 veículos ativos (teto anti-abuso, não limite de plano) | 409 | `VEHICLE_LIMIT_REACHED` |
| Operação acima do plano (ex.: paradas na rota) | 403 | `ENTITLEMENT_EXCEEDED` + `entitlement`, `limit` |

## Rotas e importação
| POST ✅ | `/routes` | `{serviceDate, name?, vehicleId?, start?:{lat,lng,label?}, endMode?, end?}` + `Idempotency-Key` opcional (8–100 `[A-Za-z0-9_.:-]`) → 201 `Route`. Mesma chave + mesmo corpo: a mesma rota (resposta perdida, tentativas simultâneas); corpo diferente: 409 `IDEMPOTENCY_KEY_REUSED`; rota da chave arquivada: 404. A chave é por usuário (CTO REVIEW 011-R1) |
| GET ✅ | `/routes?from=&to=` | resumos `[{id, serviceDate, name, vehicleId, createdAt, status, progress}]` (padrão: hoje ± 30 dias; máx. 366 dias). `status` e `progress` desde o ciclo 3.2.1 |
| GET ✅ | `/routes/{id}` | `Route` com versão atual, paradas na sequência e encomendas |
| PUT ✅ | `/routes/{id}` | plano completo (+ `version`) → `Route` |
| DELETE ✅ | `/routes/{id}` | 204 (arquiva; some da API, encomendas inclusive) |
| GET ✅ | `/routes/{id}/versions` | histórico `[{number, kind, quality, stopCount, createdAt}]` |
| POST ✅ | `/imports` | `{source:"PASTE", text}` → 201 `ImportBatch` |
| GET ✅ | `/imports/{batchId}` | → `ImportBatch` |
| PUT ✅ | `/imports/{batchId}/lines/{lineNo}` | `{resolution, fields?, text?, version?}` → `ImportBatch`. `text` (só com `FIXED`, sem `fields`, até 300 caracteres, uma linha): o servidor relê a linha com o leitor da colagem; o `raw` original fica guardado (CTO REVIEW 011-R1) |
| POST ✅ | `/routes/{id}/imports/{batchId}/commit?version=V&onDuplicateParcel=REJECT|SKIP` + `Idempotency-Key` | `version` (a do lote que a pessoa revisou) e a chave (8–100 `[A-Za-z0-9_.:-]`) são **obrigatórias**: sem elas, 400 (ADR-0011). → `{stopsCreated, parcelsCreated, mergedIntoExistingStops, skippedDuplicateLineNos, route}` |
| POST ✅ | `/imports/{batchId}/commit-recovery` + `Idempotency-Key` | `{routeId, version, onDuplicateParcel}`, os mesmos dados da confirmação sem resposta → `{outcome: COMMITTED|NOT_APPLIED, committedRouteId, attempt: OWN|OTHER|UNKNOWN, batch}` |
| POST ⏳ | `/imports` (multipart CSV) | mapeamento de colunas (US-402) |
| PUT ✅ | `/routes/{id}/stops/{stopId}` | `{priority, locked, windowStart?, windowEnd?, serviceTimeS?, notes?, version?}` → `Route` |
| PUT ✅ | `/routes/{id}/sequence` | `{stopIds:[...], version?}` → `Route` com nova versão `MANUAL` (sem mudança = sem versão) |

**Rotas (ciclo 5).**
- `Route`: `{id, serviceDate, name, vehicleId, start, endMode: RETURN_TO_START|FIXED_END|OPEN, end, status:
  PLANNING|IN_PROGRESS|COMPLETED, progress:{stops, stopsCompleted, parcels, delivered, failed, open}, nextStopId,
  currentVersion:{number, kind: IMPORT|MANUAL|OPTIMIZED|REOPTIMIZED, quality, stopCount, createdAt}, stops:[...], version}`.
  Nome padrão "Rota dd/MM/aaaa"; `end` obrigatório só com `FIXED_END`; veículo precisa ser do usuário e ativo.
- Parada: `{id, seq, status: PENDING|ACTIVE|PARTIAL|COMPLETED, address, priority: NORMAL|HIGH|URGENT, locked,
  windowStart, windowEnd, serviceTimeS, notes, parcels:[{id, externalId, complement, status, failureReason, version}], version}`.
- **Encomenda já na rota** (mesmo id externo, sem diferenciar caixa): padrão `REJECT` ⇒ 409 `PARCEL_ALREADY_IN_ROUTE`
  com `lineNos`, nada gravado; `onDuplicateParcel=SKIP` pula essas linhas e devolve `skippedDuplicateLineNos`.
  Nunca duplica nem descarta em silêncio (CTO REVIEW 002, item 3).
- Parada traz `groupingBasis`: `TEXTUAL_KEY` ou `SINGLE`.
- **Commit:** exige lote revisado (`IMPORT_NOT_READY`) e não usado (`IMPORT_ALREADY_COMMITTED`); depois o lote fica
  somente leitura. Mesma chave de parada junta encomendas, inclusive com paradas que já estavam na rota. Novas paradas
  entram no fim da sequência. Limite do plano `route.max_stops` ⇒ 403 `ENTITLEMENT_EXCEEDED` (Free = 20); teto técnico
  de 500 paradas por rota ⇒ 409 `ROUTE_STOP_LIMIT`. Ver [`docs/product/PLANS.md`](../product/PLANS.md).
- **Versão revisada (ADR-0011):** lote aberto em outra versão ⇒ 409 `VERSION_CONFLICT`, nada gravado. Lote já usado ⇒ 409
  `IMPORT_ALREADY_COMMITTED`, mesmo no reenvio da confirmação vencedora; a chave dela com outra rota, versão ou política ⇒
  409 `IDEMPOTENCY_KEY_REUSED`, que tem precedência.
- **Recuperação:** `NOT_APPLIED` só sai depois de a versão informada ser encerrada: nenhuma confirmação dela grava depois,
  de nenhum aparelho. Repetir não encerra a versão seguinte. `COMMITTED` traz a rota real e de quem é a gravação: `OWN`,
  `OTHER` ou `UNKNOWN` (lote anterior à V19); a chave da vencedora nunca aparece. Versão futura ⇒ 409 `VERSION_CONFLICT`.
  Trava ocupada por mais de 1 s (`di.imports.recovery-lock-wait`) ⇒ 503 `COMMIT_STATUS_UNKNOWN` com `Retry-After: 2`: o
  resultado segue desconhecido, e só a recuperação deve ser repetida. `GET /imports/{id}` aberto não prova nada.
- **Trava (`locked: true`):** prende a parada na posição em que está. Ordem manual que mova parada travada ⇒ 409
  `LOCKED_POSITION_VIOLATED`; que mova parada já visitada (nenhuma encomenda aberta) ⇒ 409 `SETTLED_STOP_MOVED`;
  que não seja permutação exata ⇒ 400 `stopIds`.

**Geocodificação na importação (ciclo 2.5 ✅).**
- Cada linha tem `geo: {status, location, reasons, candidates, provider, dataset, attempts, error}`;
  `status`: `PENDING`, `PROCESSING`, `LOCATED`, `NEEDS_REVIEW`, `AMBIGUOUS`, `NOT_FOUND`, `OUT_OF_COVERAGE`, `MANUAL`,
  `IGNORED`, `FAILED`. Um worker geocodifica em segundo plano (o cliente consulta `GET /imports/{id}`).
- `FAILED` (ciclo 2.5.7) = tentativas esgotadas por falha da base/infra (`error` traz o código). É estado final: o app
  para de consultar e oferece **tentar de novo** ou **pino manual** (`PUT …/location`, que funciona a partir de `FAILED`).
- `POST /imports/{id}/geocoding/retry` ✅ → lote: volta as linhas `FAILED` (e `PENDING` paradas) a `PENDING` com
  tentativas zeradas. Lote de outro usuário ⇒ 404; lote já confirmado ⇒ 409. Resultado de tentativa antiga é descartado.
- Memória privada só é aplicada sozinha quando confere logradouro + número + bairro + cidade + UF + CEP **e** o
  complemento. Sem CEP ou complemento diferente ela vira **sugestão**: linha `NEEDS_REVIEW` com o 1º candidato
  `provider: USER_MEMORY`, `reasons` com `MEMORY_NEEDS_CONFIRMATION` e `NO_POSTAL_CODE`/`COMPLEMENT_DIFFERS`.
- `location`: `{lat, lng, precision, confidence, source: GEOCODER|CANDIDATE|MANUAL|MEMORY, entrance, snapM}`.
- `PUT /imports/{id}/lines/{lineNo}/location` ✅: `{candidateRank}` **ou** `{lat, lng, entrance?}` + `remember?`,
  `version?` → `{location:{lineNo, geoStatus, source, precision, snapM, remembered, batchVersion}, warnings}`.
  422 `OUTSIDE_COVERAGE` (pino longe da base carregada), 422 `LOCATION_NOT_ROUTABLE` (+ `snapMeters`, `limitMeters`;
  encaixe na via > 150 m), 503 `ROUTING_UNAVAILABLE`; aviso `SNAP_FLAG` acima de 50 m. Limites configuráveis.
- Corrigir o endereço (`FIXED`) apaga candidatos e ponto e volta a `PENDING`.
- `stopGroups[]`: `{stopGroup, lineNos, parcels, basis: SINGLE|GEO_CONFIRMED|USER_CONFIRMED|NEEDS_CONFIRMATION|TEXTUAL_KEY,
  maxDistanceMeters}`. `PUT /imports/{id}/lines/{n}` aceita `confirmGroup: true` (confirmar) ou `standalone: true`
  (separar). Proximidade sozinha nunca junta linhas.
- `blockers`: `NO_ACTIVE_LINES` (todas as linhas tiradas: lote vazio nunca vira paradas, CTO REVIEW 012),
  `IMPORT_NOT_READY`, `LOCATION_PENDING`, `GROUP_NOT_CONFIRMED`; commit com bloqueio ⇒ 409
  `IMPORT_NOT_READY` + `blockers`. `geoStats`: linhas por estado. Paradas recebem `location` e `groupingBasis`.
- `di.imports.location.required` (padrão `true`): sem ponto, sem commit.

**Importação (ciclo 4).** O lote existe sem rota: é revisado primeiro e ligado à rota no commit (ciclo 5).
Antes, o contrato aninhava a importação em `/routes/{id}`.
- Limites: texto ≤ 50.000 caracteres, ≤ 500 linhas não vazias (linhas em branco são ignoradas), linha > 300
  caracteres é guardada truncada com `LINE_TOO_LONG`.
- `ImportBatch`: `{id, source, createdAt, stats:{lines, ok, warnings, needsReview, ignored, stops}, readyToCommit,
  stopGroups:[{stopGroup, lineNos, parcels}], lines:[...], version}`.
- Linha: `{lineNo, raw, rawTruncated, fields:{street, number, complement, district, city, state, postalCode, parcelId},
  unparsed, issues:[{code, severity, acceptable}], status: OK|WARNING|NEEDS_REVIEW|IGNORED, resolution, standalone, stopGroup}`.
- `severity` (CTO REVIEW 002): `WARNING` (não bloqueia), `CORRECTABLE` (bloqueia até `FIXED` ou `ACCEPTED`),
  `BLOCKING` (só `FIXED` ou `IGNORED`), `NEEDS_LOCATION` (sem como localizar: `FIXED` com localidade ou `IGNORED`; pino
  manual depois). `ACCEPTED` com problema não aceitável ⇒ 409 `ISSUE_NOT_ACCEPTABLE`. Um problema impeditivo que surge
  depois (ex.: duplicidade criada por outra correção) volta a bloquear mesmo linha já aceita.
- `standalone: true` no `PUT` tira a linha do agrupamento automático (parada própria). `stopGroups[].basis`:
  `TEXTUAL_KEY` (mesmo texto normalizado — indicação preliminar, sem confirmação geográfica) ou `SINGLE`.
- Linha longa corrigida (`FIXED`) deixa de ter `LINE_TOO_LONG`; o texto original segue truncado (`rawTruncated`).
- Até 20 lotes não usados por usuário (`di.imports.max-open-batches-per-user`) ⇒ 409 `IMPORT_LIMIT_REACHED`.
- `resolution`: `PENDING`, `ACCEPTED` (aceita os problemas), `FIXED` (exige `fields`; problemas recalculados),
  `IGNORED` (fora da rota, mas a linha continua guardada). `readyToCommit` = nenhuma linha `NEEDS_REVIEW`.
- Códigos de problema e regras: [`docs/research/ADDRESS_PARSING.md`](../research/ADDRESS_PARSING.md).
- Lote de outro usuário ⇒ 404 `NOT_FOUND`; `version` desatualizada ⇒ 409 `VERSION_CONFLICT`.

## Otimização (ciclo 2.5 ✅ — assíncrona)
Especificação gerada do código: [`openapi.json`](openapi.json). Fluxo: importação → geocodificação → revisão →
agrupamento → commit → **otimização** → aplicação.

| Método | Caminho | Contrato |
|---|---|---|
| POST ✅ | `/routes/{routeId}/optimizations` | `{kind?: OPTIMIZE\|REOPTIMIZE, objective?: DURATION\|DISTANCE, departureTime?: "HH:mm", currentPosition?: {lat,lng}, approvals?: [{stopId, constraint, routeRevision}]}` + `Idempotency-Key` opcional → **202** `Run` + `Location` + `Retry-After` |
| GET ✅ | `/routes/{routeId}/optimizations/{id}` | → `Run` (consultar até estado final) |
| DELETE ✅ | `/routes/{routeId}/optimizations/{id}` | cancela se `QUEUED`/`RUNNING` → `Run`; senão 409 `OPTIMIZATION_NOT_CANCELLABLE`. Em `RUNNING`, o OR-Tools para em até ~250 ms (ciclo 2.5.7); uma chamada à matriz ou à geometria já em curso termina antes |
| POST ✅ | `/routes/{routeId}/optimizations/{id}/apply` | cria versão `OPTIMIZED`/`REOPTIMIZED` imutável → `Route` |

**Estados (`Run.status`):** `QUEUED` → `RUNNING` → `SUCCEEDED` | `FAILED` | `CANCELLED` | `STALE`. Nunca aplicar
automaticamente: o usuário chama `apply`.
- `Run`: `{id, routeId, kind, objective, status, routeRevision, attempts, queuedAt, startedAt, finishedAt, errorCode,
  errorDetails, proposal, appliedVersionId, appliedAt}`.
- `proposal`: `{quality: OPTIMAL|FEASIBLE_APPROXIMATE|INFEASIBLE, objective, strategy, sequence (ordem completa:
  concluídas + futuras), futureSequence, completedInOrder, metrics:{distanceM, durationS, travelS, serviceS, waitS,
  lateS, feasible, hardViolations, softViolations}, current (mesmas métricas da ordem atual), baselines:[{strategy,
  metrics, score, solveMillis, solverStatus}], violations:[{type, kind: HARD|SOFT, stopId}], conflicts:[{stopId, type,
  requiresDecision}], explanation, geometry:{polyline6, distanceM, durationS}, timings:{queueMs, snapshotMs, matrixMs,
  optimizeMs, geometryMs, totalMs}, matrix:{points, provider, freeFlow, poorlySnappedPoints}}`.
- `explanation` (sem IA; tudo do validador): `{physicalSavings:{distanceM, distancePct, durationS, durationPct}` (contra a
  ordem atual, só quando as duas são viáveis), `scoreImprovementPct` (inclui penalidades de preferência — **não** é
  economia física), `stopsMoved, moves:[{stopId, from, to}], lockedPreserved, settledPreserved, hardWindowsMet,
  hardWindows, preferredLate, locationsNeedingReview:[stopId], notes:[...], disclaimers:
  ["DURATIONS_ARE_ESTIMATES_WITHOUT_LIVE_TRAFFIC", "DISTANCES_ARE_OF_FASTEST_ROUTES"]}`.
- `notes`: `APPROXIMATE_SOLUTION_NOT_PROVEN_OPTIMAL`, `PROVEN_OPTIMAL`, `INFEASIBLE_CANNOT_APPLY`,
  `BASELINE_KEPT_SOLVER_NOT_BETTER`, `USER_APPROVED_RELAXATIONS_APPLIED`, `SOME_LOCATIONS_ARE_APPROXIMATE`,
  `GEOMETRY_UNAVAILABLE`.

**Erros ao pedir (síncronos):**
| HTTP | `code` | Quando |
|---|---|---|
| 409 | `NO_STOPS` | rota sem paradas |
| 409 | `STOPS_WITHOUT_LOCATION` (+ `stopIds`, `count`) | parada pendente sem ponto |
| 409 | `ROUTE_START_REQUIRED` | sem partida (ou retorno sem partida) |
| 409 | `ROUTE_IN_PROGRESS` | `OPTIMIZE` com parada já concluída: use `REOPTIMIZE` |
| 409 | `CURRENT_POSITION_REQUIRED` | `REOPTIMIZE` sem `currentPosition` |
| 409 | `CONSTRAINT_DECISION_REQUIRED` (+ `conflicts:[{stopId, constraint}]`, `routeRevision`) | janela obrigatória vencida ou trava impossível sem aprovação |
| 409 | `RELAXATION_OUTDATED` (+ `routeRevision`) | aprovação dada sobre outra revisão da rota, num pedido **novo** (o reenvio idêntico com a mesma `Idempotency-Key` devolve o pedido original, mesmo que a rota tenha mudado depois) |
| 503 | `OPTIMIZATION_QUEUE_FULL` | teto global da fila atingido (vale também com pedidos simultâneos, ciclo 2.5.7) |
| 400 | `currentPosition` | latitude fora de −90..90 ou longitude fora de −180..180 (ciclo 2.5.7; antes 500) |
| 400 | `approvals` | `constraint` desconhecida ou que não exige decisão; `stopId` inválido (ciclo 2.5.7; antes 500) |
| 409 | `OPTIMIZATION_ALREADY_ACTIVE` | já há uma ativa nesta rota |
| 409 | `IDEMPOTENCY_KEY_REUSED` | mesma chave com pedido diferente |
| 429 | `OPTIMIZATION_ACTIVE_LIMIT` / `OPTIMIZATION_DAILY_LIMIT` (+ `limit`) | entitlements `optimization.max_active` / `optimization.daily_runs` |
| 503 | `OPTIMIZATION_QUEUE_FULL` | fila global no teto |

**Aprovação de flexibilização:** vinculada à parada **e** à restrição (`WINDOW_ALREADY_CLOSED`,
`LOCK_ON_SETTLED_POSITION`, `LOCK_OUT_OF_RANGE`) **e** à revisão da rota (`routeRevision`, do 409 ou de `GET /routes/{id}`).
Janelas das paradas são **obrigatórias** neste ciclo.

**Erros assíncronos (`errorCode` com `status = FAILED`/`STALE`):** `ROUTING_UNAVAILABLE` (esgotou tentativas),
`WORKER_LOST`, `EXPIRED` (parado na fila além do prazo), `ROUTE_NOT_FOUND`, `INTERNAL_ERROR`, códigos de pré-condição
acima; `STALE`: `ROUTE_CHANGED_BEFORE_START` / `ROUTE_CHANGED_DURING_OPTIMIZATION`. Durante nova tentativa o pedido
volta a `QUEUED` com `errorCode` informativo (`ROUTING_UNAVAILABLE`, `WORKER_LOST_RETRYING`).

**Aplicar:** 409 `OPTIMIZATION_STALE` (+ `routeRevision`; a execução vira `STALE`), `OPTIMIZATION_NOT_APPLICABLE`
(+ `status`), `OPTIMIZATION_ALREADY_APPLIED`, `RESULT_INFEASIBLE`. Proteção contra obsoleto: `route.revision` (mantida
por triggers do banco em paradas, encomendas, eventos e versões; desde o ciclo 2.5.7 também em mudanças do PLANO:
partida, destino, `endMode`, veículo, data e arquivamento — nome e rótulos não contam). Toda resposta de planejamento
(`PUT /routes/{id}`, reordenar, editar parada, confirmar importação) devolve a `revision` já atualizada.

## Execução
| POST ✅ | `/parcels/{id}/transitions` | `{to, reason?, deviceTime?, location?:{lat,lng}}` + `Idempotency-Key` opcional → `{parcel, event, replayed}` |
| POST | `/sync` | `{operations:[{idempotencyKey,type,payload,deviceTime}]}` → resultados por operação (`APPLIED`,`DUPLICATE`,`REJECTED{code}`) |
| GET | `/sync/changes?since=cursor` | alterações do servidor para o app |

**Transições (ciclo 5).** Tabela do PRD §4; fora dela ⇒ 409 `INVALID_TRANSITION`. `FAILED` exige `reason`
(`RECIPIENT_ABSENT|ADDRESS_NOT_FOUND|REFUSED|ACCESS_DENIED|BUSINESS_CLOSED|DAMAGED|OTHER`); motivo só com `FAILED` ou
`CANCELLED`. `deviceTime` (horário da ação no celular) aceito até 5 min no futuro e 7 dias no passado; ausente = horário
do servidor. Cada transição grava um `delivery_event` imutável. `Idempotency-Key` (8–100 caracteres): mesma chave +
mesmo conteúdo (encomenda, destino, motivo, `deviceTime`, local — impressão SHA-256 gravada no evento) ⇒ 200 com o
resultado original e `replayed: true`, **inclusive com tentativas simultâneas**; mesma chave com conteúdo diferente ⇒
409 `IDEMPOTENCY_KEY_REUSED`. `/sync` (lote offline) fica para a Fase 3.

**Offline e sincronização — NÃO implementados (Fase 3).** Hoje só existe o que serve de base: `Idempotency-Key` nas
transições e na otimização, `deviceTime` com tolerância, eventos imutáveis e `route.revision` para detectar conflito.
Faltam: `POST /sync` e `GET /sync/changes` (linhas acima, sem ✅), cursor de alterações, fila local no app, regra de
conflito quando a rota mudou no servidor enquanto o app estava offline e reenvio após falha. O app não deve prometer
funcionamento offline além de consultar a rota já baixada até essas peças existirem.

## Memória de endereços (ciclo 2.5 ✅ — privada por usuário)
| Método | Caminho | Contrato |
|---|---|---|
| GET ✅ | `/address-memory` | `[{id, addressKey, lat, lng, entrance, source: CANDIDATE\|MANUAL, snapM, uses, createdAt, updatedAt}]` |
| DELETE ✅ | `/address-memory/{id}` | 204; apaga de vez (LGPD). Memória de outro usuário ⇒ 404 |

Gravada com `remember: true` em `PUT /imports/{id}/lines/{n}/location`. Reaproveitada em importações futuras do MESMO
usuário. Chave (ciclo 2.5.7): logradouro + número com sufixo + bairro + cidade + UF + CEP, mais o complemento à parte.
Aplicada sozinha só com tudo igual e CEP presente; senão vira sugestão para revisão. Memórias gravadas antes do 2.5.7
(chave antiga) não são mais aplicadas sozinhas. Nunca compartilhada.
