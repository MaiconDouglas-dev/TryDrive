-- V11 (ciclo 2.5.4–2.5.5, CTO REVIEW 005): versões imutáveis com o resultado da otimização e fila de otimização em
-- PostgreSQL.

-- ---------- 1. Versões imutáveis com o resultado completo ----------
ALTER TABLE route_version
    ADD COLUMN previous_version_id uuid REFERENCES route_version (id),
    ADD COLUMN optimization_run_id uuid,
    ADD COLUMN objective           varchar(10),
    ADD COLUMN strategy            varchar(30),
    ADD COLUMN distance_m          bigint,
    ADD COLUMN duration_s          bigint,
    ADD COLUMN travel_s            bigint,
    ADD COLUMN service_s           bigint,
    ADD COLUMN wait_s              bigint,
    ADD COLUMN late_s              bigint,
    ADD COLUMN details             jsonb;      -- violações, conflitos, baselines, geometria, explicação

-- ---------- 2. Fila de otimização (PostgreSQL, SELECT … FOR UPDATE SKIP LOCKED) ----------
CREATE TABLE optimization_run (
    id                 uuid         PRIMARY KEY,
    route_id           uuid         NOT NULL,
    user_id            uuid         NOT NULL,
    kind               varchar(12)  NOT NULL CHECK (kind IN ('OPTIMIZE', 'REOPTIMIZE')),
    objective          varchar(10)  NOT NULL CHECK (objective IN ('DISTANCE', 'DURATION')),
    status             varchar(10)  NOT NULL
        CHECK (status IN ('QUEUED', 'RUNNING', 'SUCCEEDED', 'FAILED', 'CANCELLED', 'STALE')),
    route_revision     bigint       NOT NULL,           -- revisão da rota quando o pedido foi aceito
    request            jsonb        NOT NULL,           -- partida, posição atual, aprovações de flexibilização
    request_hash       varchar(64)  NOT NULL,
    idempotency_key    varchar(100),
    attempts           integer      NOT NULL DEFAULT 0,
    max_attempts       integer      NOT NULL,
    worker             varchar(80),
    heartbeat_at       timestamptz,
    queued_at          timestamptz  NOT NULL,
    started_at         timestamptz,
    finished_at        timestamptz,
    expires_at         timestamptz  NOT NULL,           -- QUEUED além disto vira FAILED/EXPIRED
    error_code         varchar(40),
    result             jsonb,                           -- proposta, métricas, explicação, tempos por fase
    applied_version_id uuid REFERENCES route_version (id),
    applied_at         timestamptz,
    CONSTRAINT fk_optimization_route_owner FOREIGN KEY (route_id, user_id) REFERENCES route (id, user_id)
        ON DELETE CASCADE
);
-- No máximo uma otimização ativa por rota.
CREATE UNIQUE INDEX uq_optimization_active_route ON optimization_run (route_id) WHERE status IN ('QUEUED', 'RUNNING');
CREATE INDEX ix_optimization_queue ON optimization_run (status, queued_at) WHERE status IN ('QUEUED', 'RUNNING');
CREATE INDEX ix_optimization_user ON optimization_run (user_id, queued_at DESC);
CREATE UNIQUE INDEX uq_optimization_idempotency ON optimization_run (user_id, idempotency_key)
    WHERE idempotency_key IS NOT NULL;

ALTER TABLE route_version ADD CONSTRAINT fk_route_version_run
    FOREIGN KEY (optimization_run_id) REFERENCES optimization_run (id) ON DELETE SET NULL;

-- ---------- 3. Entitlements de otimização (valores = HIPÓTESES de produto, configuráveis no banco) ----------
-- optimization.max_active: otimizações QUEUED+RUNNING por usuário (1 aprovado pelo CTO para o MVP).
-- optimization.daily_runs: proteção contra abuso (pedidos por dia).
INSERT INTO plan_entitlement (plan_code, key, value_int, value_bool) VALUES
    ('FREE', 'optimization.max_active', 1, NULL),
    ('FREE', 'optimization.daily_runs', 20, NULL),
    ('DAY_PASS', 'optimization.max_active', 1, NULL),
    ('DAY_PASS', 'optimization.daily_runs', 100, NULL),
    ('PRO', 'optimization.max_active', 1, NULL),
    ('PRO', 'optimization.daily_runs', 200, NULL),
    ('PREMIUM', 'optimization.max_active', 1, NULL),
    ('PREMIUM', 'optimization.daily_runs', 500, NULL);
