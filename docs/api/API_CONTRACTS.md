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

## Auth
| Método | Caminho | Corpo → Resposta |
|---|---|---|
| POST | `/auth/register` ✅ | `{email,password}` → 201 `{userId}` |
| POST | `/auth/login` ✅ | `{email,password,deviceLabel?}` → 200 `TokenResponse` |
| POST | `/auth/refresh` ✅ | `{refreshToken}` → 200 `TokenResponse` (rotação) |
| POST | `/auth/logout` ✅ | `{refreshToken}` → 204 (idempotente) |
| POST | `/auth/logout-all` ✅ | Bearer → 204 (revoga todos os refresh do usuário) |
| POST | `/auth/password/forgot` ⏳ | `{email}` → 202 sempre — depende de provedor de e-mail |
| POST | `/auth/password/reset` ⏳ | `{token,newPassword}` → 204 |

✅ implementado no ciclo 2 · ⏳ planejado. `displayName` e verificação de e-mail foram adiados (perfil no ciclo 3;
verificação depende do provedor de e-mail).

`TokenResponse`: `{tokenType:"Bearer", accessToken, expiresIn (s), refreshToken, refreshTokenExpiresAt}`.
- **Access token:** JWT RS256, 15 min, header `kid`, claims `iss, sub (userId), iat, exp, jti`. Sem e-mail ou outro dado pessoal.
- **Refresh token:** opaco (32 bytes aleatórios, base64url, 43 caracteres), 30 dias; o banco guarda só o SHA-256.
  Cada uso gera um novo e invalida o anterior. Reapresentar um token já trocado revoga a família inteira (todas as
  sessões daquele login), e o usuário precisa entrar de novo.
- **Logout:** o access token já emitido continua válido até expirar (≤ 15 min). Aceito pela ADR-0007.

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
| POST ✅ | `/routes` | `{serviceDate, name?, vehicleId?, start?:{lat,lng,label?}, endMode?, end?}` → 201 `Route` |
| GET ✅ | `/routes?from=&to=` | resumos (padrão: hoje ± 30 dias; máx. 366 dias) |
| GET ✅ | `/routes/{id}` | `Route` com versão atual, paradas na sequência e encomendas |
| PUT ✅ | `/routes/{id}` | plano completo (+ `version`) → `Route` |
| DELETE ✅ | `/routes/{id}` | 204 (arquiva; some da API, encomendas inclusive) |
| GET ✅ | `/routes/{id}/versions` | histórico `[{number, kind, quality, stopCount, createdAt}]` |
| POST ✅ | `/imports` | `{source:"PASTE", text}` → 201 `ImportBatch` |
| GET ✅ | `/imports/{batchId}` | → `ImportBatch` |
| PUT ✅ | `/imports/{batchId}/lines/{lineNo}` | `{resolution, fields?, version?}` → `ImportBatch` |
| POST ✅ | `/routes/{id}/imports/{batchId}/commit?onDuplicateParcel=REJECT|SKIP` | → `{stopsCreated, parcelsCreated, mergedIntoExistingStops, skippedDuplicateLineNos, route}` |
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
- **Trava (`locked: true`):** prende a parada na posição em que está. Ordem manual que mova parada travada ⇒ 409
  `LOCKED_POSITION_VIOLATED`; que mova parada já visitada (nenhuma encomenda aberta) ⇒ 409 `SETTLED_STOP_MOVED`;
  que não seja permutação exata ⇒ 400 `stopIds`.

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

## Otimização
`POST /routes/{id}/optimizations`
```json
{ "objective": "MIN_DURATION", "timeLimitMs": 8000, "scope": "ALL|REMAINING",
  "weights": {"distance":0.3,"duration":0.5,"cost":0.2} }
```
→ 202 `{runId,status:"QUEUED"}` · `GET /routes/{id}/optimizations/{runId}` →
```json
{ "status":"DONE", "versionId":"…", "quality":"FEASIBLE_APPROXIMATE",
  "totals":{"distanceM":84210,"durationS":21300,"estimatedCostCents":4630},
  "baseline":{"strategy":"NEAREST_NEIGHBOR","distanceM":97300,"durationS":24900},
  "violations":[{"stopId":"…","type":"TIME_WINDOW","detail":"chega 14:20, janela até 14:00"}],
  "unreachableStopIds":[], "matrixProvider":"osrm", "solveMs":7950,
  "explanation":[{"code":"REMAINING_ONLY","params":{"kept":10}}] }
```
Os números acima são **ilustrativos** (formato), não resultados.
`GET /routes/{id}/versions` · `POST /routes/{id}/versions/{versionId}/activate`.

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

## Memória de endereços
| GET | `/addresses/{id}/memory` | |
| PUT | `/addresses/{id}/memory` | `{correctedLocation, entranceLocation, notes, recurring}` |
