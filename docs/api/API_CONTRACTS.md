# Contratos iniciais da API (rascunho v0)

_2026-12-12 · Base: `/api/v1` · JSON · Auth: `Authorization: Bearer <access>` exceto `/auth/*`.
O OpenAPI definitivo será gerado pelo springdoc a partir do código (Fase 1); este é o contrato-alvo._

## Convenções
- IDs UUID. Datas ISO-8601 UTC; `serviceDate` é data local.
- Dinheiro em centavos (`*Cents`), distâncias em metros (`*M`), durações em segundos (`*S`).
- Erros: RFC 9457 `application/problem+json` com `code` estável (ex.: `INVALID_TRANSITION`, `ENTITLEMENT_EXCEEDED`).
- Recurso de outro usuário ⇒ **404**. Conflito de versão ⇒ 409 (`If-Match`/`version`).
- Mutações vindas do app offline aceitam `Idempotency-Key`.
- Paginação por cursor: `?limit=&cursor=`.

## Auth
| Método | Caminho | Corpo → Resposta |
|---|---|---|
| POST | `/auth/register` | `{email,password,displayName}` → 201 `{userId}` (e-mail de verificação) |
| POST | `/auth/login` | `{email,password,deviceLabel}` → `{accessToken,expiresIn,refreshToken}` |
| POST | `/auth/refresh` | `{refreshToken}` → novo par (rotação) |
| POST | `/auth/logout` | `{refreshToken}` → 204 |
| POST | `/auth/logout-all` | → 204 |
| POST | `/auth/password/forgot` | `{email}` → 202 sempre |
| POST | `/auth/password/reset` | `{token,newPassword}` → 204 |

## Usuário e veículos
| GET/PATCH | `/me` | perfil + preferências |
| DELETE | `/me` | exclusão de conta (assíncrona) |
| GET | `/me/entitlements` | `{plan:"FREE", entitlements:{"route.max_stops":20,...}}` |
| GET/POST | `/vehicles` | lista / cria |
| GET/PATCH/DELETE | `/vehicles/{id}` | |

## Rotas e importação
| POST | `/routes` | `{serviceDate,name,vehicleId,start:{lat,lng}|{addressId},endMode,end?}` → `Route` |
| GET | `/routes?from=&to=` | lista |
| GET | `/routes/{id}` | rota + versão atual + paradas |
| POST | `/routes/{id}/imports` | `{source:"PASTE"|"MANUAL", text}` ou multipart CSV → `ImportBatch` |
| GET | `/routes/{id}/imports/{batchId}` | linhas com `parsed`, `issues[]` |
| PATCH | `/routes/{id}/imports/{batchId}/lines/{lineNo}` | `{resolution:"ACCEPTED"|"FIXED"|"IGNORED", fixed?}` |
| POST | `/routes/{id}/imports/{batchId}/commit` | cria endereços/paradas/encomendas → `{stopsCreated,parcelsCreated,merged}` |
| PATCH | `/routes/{id}/stops/{stopId}` | prioridade, `lockedPosition`, janela, tempo de serviço, notas |
| PUT | `/routes/{id}/sequence` | ordem manual `{stopIds:[...]}` → nova `RouteVersion(kind=MANUAL)` |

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
| POST | `/parcels/{id}/transitions` | `{to:"DELIVERED"|"FAILED"|…, reason?, deviceTime, location?}` + `Idempotency-Key` |
| POST | `/sync` | `{operations:[{idempotencyKey,type,payload,deviceTime}]}` → resultados por operação (`APPLIED`,`DUPLICATE`,`REJECTED{code}`) |
| GET | `/sync/changes?since=cursor` | alterações do servidor para o app |

## Memória de endereços
| GET | `/addresses/{id}/memory` | |
| PUT | `/addresses/{id}/memory` | `{correctedLocation, entranceLocation, notes, recurring}` |
