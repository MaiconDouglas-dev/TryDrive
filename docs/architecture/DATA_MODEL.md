# Modelo de Dados Preliminar

_Versão 0.1 · 2026-12-12 · PostgreSQL 17/18 + PostGIS (versão fixada no scaffold) · Status: proposta_

## 1. Conceitos-chave
- **Address (endereço)**: local normalizado do usuário (pode se repetir entre rotas). Contém geometria e confiança.
- **Stop (parada)**: visita em uma rota a um endereço. Uma parada contém **N encomendas**.
- **Parcel (encomenda)**: item físico com identificador da plataforma. Estado de entrega vive aqui.
- **Route / RouteVersion**: rota do dia e suas versões (manual, otimizada, reotimizada) — histórico imutável.
- **AddressMemory**: conhecimento privado do usuário sobre um endereço (pino corrigido, entrada, notas).

## 2. Diagrama ER

```mermaid
erDiagram
  APP_USER ||--o{ REFRESH_TOKEN : has
  APP_USER ||--|| USER_PROFILE : has
  APP_USER ||--o{ VEHICLE : owns
  APP_USER ||--o{ ADDRESS : owns
  APP_USER ||--o{ ROUTE : plans
  APP_USER ||--o| SUBSCRIPTION : has
  PLAN ||--o{ SUBSCRIPTION : defines
  PLAN ||--o{ PLAN_ENTITLEMENT : grants
  ADDRESS ||--o| ADDRESS_MEMORY : enriched_by
  ADDRESS ||--o{ GEOCODE_RESULT : resolved_by
  ROUTE ||--o{ IMPORT_BATCH : fed_by
  IMPORT_BATCH ||--o{ IMPORT_LINE : contains
  ROUTE ||--o{ STOP : has
  STOP }o--|| ADDRESS : at
  STOP ||--o{ PARCEL : contains
  PARCEL ||--o{ DELIVERY_EVENT : history
  ROUTE ||--o{ ROUTE_VERSION : versions
  ROUTE_VERSION ||--o{ ROUTE_VERSION_STOP : sequence
  ROUTE }o--o| VEHICLE : uses
  ROUTE ||--o{ OPTIMIZATION_RUN : optimized_by
  APP_USER ||--o{ SYNC_OPERATION : sends
```

## 3. Entidades (colunas principais)
Convenções: PK `id uuid` (UUIDv7 gerado na aplicação, ordenável), `created_at/updated_at timestamptz`,
`version bigint` (lock otimista), toda tabela de dados do usuário tem `user_id` NOT NULL.

| Tabela | Colunas principais | Observações |
|---|---|---|
| `app_user` | email (citext, unique), password_hash, email_verified_at, status, deleted_at | Soft delete + rotina de anonimização |
| `refresh_token` | user_id, family_id, token_hash, expires_at, revoked_at, replaced_by, device_label | Só hash é armazenado |
| `password_reset_token` | user_id, token_hash, expires_at, used_at | Uso único |
| `user_profile` | user_id PK/FK, display_name, base_city, platforms varchar(40)[], nav_app, locale, theme, default_service_time_s | ✅ V3. Criado na primeira gravação |
| `vehicle` | user_id, type, name, fuel_type, consumption_km_per_unit numeric(6,2), fuel_price_cents int, cost_per_km_override_cents numeric(10,2), capacity_volume_l, capacity_weight_kg, archived_at | ✅ V3. Custo/km calculado na leitura (não armazenado); override só quando o usuário informa. Taxa com 2 casas de centavo. Arquivar em vez de apagar |
| `address` | user_id, raw_text, street, number, complement, district, city, state char(2), postal_code char(8), normalized_key, location geography(Point,4326), geocode_confidence numeric(3,2), geocode_source, status | `normalized_key` para dedupe; unique (user_id, normalized_key) |
| `geocode_result` | address_id, provider, query_hash, location, confidence, raw_label, fetched_at, expires_at | Respeitar termos de cache de cada provedor |
| `address_memory` | user_id, address_id, corrected_location geography, entrance_location geography, notes, recurring bool, visits int, avg_service_time_s | Privado; base da futura Address Intelligence |
| `route` | user_id, vehicle_id, service_date, name, start_lat/lng/label, end_mode, end_lat/lng/label, current_version_id, archived_at | ✅ V5. Status **derivado** das encomendas (não armazenado). Coordenadas numeric(9,6) até haver consulta espacial |
| `import_batch` | user_id, source (PASTE; CSV/XLSX/OCR depois), line_count | ✅ V4. Sem rota até o commit (ciclo 5); estatísticas calculadas na leitura |
| `import_line` | batch_id, user_id, line_no, raw_text (≤300), too_long, street, number, complement, district, city, state, postal_code, parcel_id, unparsed, issues varchar[], resolution (PENDING, ACCEPTED, FIXED, IGNORED), stop_group | ✅ V4. Campos em colunas (não jsonb) para consulta e CHECK. Nunca apagar silenciosamente |
| `stop` | route_id, user_id, stop_key, cópia do endereço (street, number, district, city, state, postal_code), priority (NORMAL/HIGH/URGENT), locked_position, window_start/end, service_time_s, notes | ✅ V5. `address_id` virá com a geocodificação. Únicos parciais: (route_id, stop_key), (route_id, locked_position) |
| `parcel` | stop_id, route_id, user_id, external_id, complement, status, failure_reason, import_batch_id, import_line_no | ✅ V5. Sem nome/telefone de destinatário (minimização). CHECK: FAILED exige motivo |
| `delivery_event` | parcel_id, user_id, from_status, to_status, reason, device_time, server_time, lat/lng, idempotency_key | ✅ V5. Append-only; único parcial (user_id, idempotency_key) |
| `route_version` | ✅ V5 (por enquanto: route_id, number, kind, quality, created_at; métricas na Fase 2) · route_id, number, kind (IMPORT, MANUAL, OPTIMIZED, REOPTIMIZED), objective, quality (OPTIMAL, FEASIBLE_APPROXIMATE, INFEASIBLE, MANUAL), total_distance_m, total_duration_s, estimated_cost_cents, violations jsonb, explanation jsonb, created_by_run_id | Imutável |
| `route_version_stop` | version_id, stop_id, seq, eta, leg_distance_m, leg_duration_s | unique(version_id, seq), unique(version_id, stop_id) |
| `optimization_run` | route_id, user_id, strategy, objective, stop_count, matrix_provider, matrix_ms, solve_ms, time_limit_ms, status, baseline jsonb, error_code | Para benchmark e auditoria |
| `plan` | code PK, name, active, price_cents, currency, billing_period, sort_order | ✅ V6. Preço é dado, não código |
| `plan_entitlement` | plan_code, key, value_int, value_bool | ✅ V6. CHECK: exatamente um valor. Ex.: `route.max_stops=20` |
| `subscription` | user_id, plan_code, status (ACTIVE, CANCELLED), starts_at, ends_at, source (MANUAL, STORE, PSP) | ✅ V6. Uma ativa por usuário; vigência checada por data. Pagamento só na Fase 5 |
| `sync_operation` | user_id, idempotency_key, op_type, payload_hash, result jsonb, received_at | unique(user_id, idempotency_key) |

## 4. Restrições e regras no banco
- `CHECK (state ~ '^[A-Z]{2}$')`, `CHECK (postal_code ~ '^[0-9]{8}$')`.
- `CHECK (window_start IS NULL OR window_end IS NULL OR window_start < window_end)`.
- FKs compostas ou checagem na aplicação garantindo que `stop.user_id = route.user_id` (anti-BOLA em profundidade).
- Transições de status validadas no domínio; banco guarda histórico append-only.
- Avaliar **Row Level Security** do Postgres como defesa adicional (ADR futura; custo de complexidade com pool de conexões).

## 5. Índices iniciais
- `address (user_id, normalized_key)` unique; `GIST (location)`.
- `route (user_id, service_date DESC)`.
- `stop (route_id)`; `parcel (stop_id)`; `parcel (user_id, external_id)`.
- `delivery_event (parcel_id, server_time)`.
- `route_version (route_id, number)` unique.
- `refresh_token (token_hash)` unique; `(user_id, family_id)`.
- `sync_operation (user_id, idempotency_key)` unique.

## 6. Dados geográficos
- `geography(Point,4326)` para pontos (distância em metros correta); `geometry` + SRID 4326 se
  precisarmos de operações topológicas pesadas (polilinhas de rota podem ficar em `bytea`/polyline codificada).
- Coordenadas arredondadas a 6 casas (~0,1 m) em chaves de cache.
- Clustering para Smart Parking (futuro): `ST_ClusterDBSCAN` sobre geography projetada — apenas pré-agrupamento.

## 7. Retenção (proposta para validação jurídica)
- Nome/telefone de destinatário: opcionais; apagados/anonimizados X dias após a rota concluir (padrão sugerido 30).
- Endereços e memória: do usuário, mantidos até exclusão pelo usuário/conta.
- Eventos de entrega: mantidos para histórico/finanças, sem PII de destinatário.

## 6. Integridade de dono no banco (V7, CTO REVIEW 002 item 7)
Além do filtro por `user_id` em toda consulta, FKs compostas garantem que filho e pai têm o mesmo dono:
| Filho | FK composta | Efeito |
|---|---|---|
| `import_line` | `(batch_id, user_id)` → `import_batch(id, user_id)` | linha só no lote do mesmo dono |
| `import_batch.committed_route_id` | `(committed_route_id, user_id)` → `route(id, user_id)` | lote só marcado por rota do mesmo dono |
| `route.vehicle_id` | `(vehicle_id, user_id)` → `vehicle(id, user_id)` | rota só com veículo do mesmo dono |
| `stop` | `(route_id, user_id)` → `route(id, user_id)` | parada só em rota do mesmo dono |
| `parcel` | `(stop_id, route_id, user_id)` → `stop(id, route_id, user_id)` | encomenda na parada **e** na rota corretas, mesmo dono |
| `parcel.import_batch_id` | `(import_batch_id, user_id)` → `import_batch(id, user_id)` | origem do mesmo dono; `SET NULL` só da coluna ao expurgar o lote |
| `delivery_event` | `(parcel_id, user_id)` → `parcel(id, user_id)` | evento só da encomenda do mesmo dono |

Colunas novas (V7): `stop.grouping_basis` (`TEXTUAL_KEY`/`SINGLE`), `import_line.standalone`,
`delivery_event.request_fingerprint` (CHECK: presente se e só se houver chave de idempotência).
`route_version_stop` → parada da mesma rota continua garantido pela aplicação (registrado como dívida).


## 7. Ciclo 2.5 — resolução geográfica, memória, fila de otimização (V9–V11)

```mermaid
erDiagram
  IMPORT_LINE ||--o{ IMPORT_LINE_CANDIDATE : "candidatos (mesmo dono)"
  APP_USER ||--o{ ADDRESS_MEMORY : "memória privada"
  ROUTE ||--o{ OPTIMIZATION_RUN : "fila"
  OPTIMIZATION_RUN |o--o| ROUTE_VERSION : "aplicada como"
  ROUTE_VERSION |o--o| ROUTE_VERSION : "versão anterior"
```

| Tabela / coluna | Papel |
|---|---|
| `geo.cnefe_building.cluster`, `spread_m` (V9) | grupos espaciais por número (DBSCAN 40 m) e dispersão |
| `import_line.geo_*` (V10) | estado geográfico, ponto escolhido, precisão, confiança, origem, motivos, proveniência, entrada, encaixe, chave da entrada (`geo_input_key`), tentativas, erro, reivindicação |
| `import_line.group_confirmed` | confirmação explícita de grupo pelo usuário |
| `import_line_candidate` | candidatos apresentados; FK composta `(line_id, user_id)` → `import_line` |
| `address_memory` | ponto/entrada confirmados pelo usuário; único ativo por `(user_id, address_key)`; apagar é definitivo |
| `stop.lat/lng/geo_precision/geo_source/entrance`; `grouping_basis` += `GEO_CONFIRMED`, `USER_CONFIRMED` | parada com ponto e motivo do agrupamento |
| `route.revision` + triggers em `stop`, `parcel`, `delivery_event`, `route_version` | revisão mantida pelo banco (proteção contra resultado obsoleto) |
| `route_version.previous_version_id, optimization_run_id, objective, strategy, distance_m, duration_s, travel_s, service_s, wait_s, late_s, details (jsonb)` | versão imutável com o resultado completo |
| `optimization_run` (V11) | fila: estado, revisão da rota no pedido, pedido (jsonb), impressão, chave de idempotência, tentativas, worker, batimento, prazos, erro, resultado (jsonb), versão aplicada |

Restrições: uma otimização ativa por rota (índice único parcial em `QUEUED/RUNNING`); `(user_id, idempotency_key)`
único; FK composta `(route_id, user_id)` → `route`; ponto obrigatório quando `geo_status` ∈ {LOCATED, MANUAL}.
Dados públicos (`geo`) sem FK para dados de usuário.

## 8. Ciclo 3.1.4 — sessões e exclusão de conta (V17, ADR-0010)
| Tabela | Colunas principais | Notas |
|---|---|---|
| `auth_session` | id (= `family_id` do refresh), user_id → `app_user` ON DELETE CASCADE, device_label, platform (`ANDROID`/`IOS`/`OTHER`), created_at, last_seen_at, reauthenticated_at, revoked_at, revoke_reason, version | uma linha por login; o access token leva `sid`; índice `ix_auth_session_user_active` (sessões ativas por usuário); backfill das famílias de refresh ativas |
| `account_deletion` | id, user_id (**sem FK**, único), status (`PENDING`/`COMPLETED`), requested_at, purge_after, completed_at, attempts, apple_revocation | recibo mínimo do pedido; sem e-mail; índice `ix_account_deletion_due` para o job |

Mudanças em restrições: `app_user.status` ganha `DELETION_PENDING` (`ck_app_user_status`); `refresh_token.revoke_reason`
ganha `PASSWORD_CHANGED`, `REVOKED_BY_USER`, `ACCOUNT_DELETION`. Migrações anteriores não foram alteradas.
Exclusão: todas as tabelas com dado do titular já tinham `ON DELETE CASCADE` até `app_user` (conferido no banco,
inclusive `optimization_run` via `route`); a remoção é um `DELETE` em `app_user` filtrado por `DELETION_PENDING`.

## 9. Correções do ciclo 3.2.1 — criação de rota idempotente (V18, CTO REVIEW 011-R1)
| Tabela | Colunas novas | Notas |
|---|---|---|
| `route` | idempotency_key varchar(100), request_fingerprint varchar(64) | `ck_route_idempotency` (as duas juntas ou nenhuma); índice único parcial `uq_route_idempotency (user_id, idempotency_key)` decide a corrida entre tentativas simultâneas. A impressão é o SHA-256 do pedido de criação. Rotas antigas ficam com as duas nulas |

## 10. Tentativa que confirmou o lote (V19, ADR-0011)

| Tabela | Colunas novas | Notas |
|---|---|---|
| `import_batch` | commit_key varchar(100), commit_version bigint, commit_policy varchar(10) | Gravadas com `committed_route_id`, na transação das entregas. `ck_import_batch_commit_intent`: as três juntas ou nenhuma. Nulas em lote aberto e em lote confirmado antes da V19 (tentativa desconhecida) |
