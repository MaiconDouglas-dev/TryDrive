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
