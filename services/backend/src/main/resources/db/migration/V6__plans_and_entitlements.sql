-- Ciclo 6: planos, entitlements e assinaturas (ADR-0008, US-901).
-- Preços e limites são DADOS. Os valores abaixo são a proposta preliminar do PRD (§11), sujeita a validação
-- comercial; alterar aqui (nova migração) ou direto no banco, nunca no código. Sem cobrança até a Fase 5.

CREATE TABLE plan (
    code            varchar(20)  PRIMARY KEY CHECK (code ~ '^[A-Z][A-Z0-9_]*$'),
    name            varchar(60)  NOT NULL,
    active          boolean      NOT NULL,
    price_cents     integer      CHECK (price_cents >= 0),
    currency        varchar(3)   CHECK (currency ~ '^[A-Z]{3}$'),
    billing_period  varchar(10)  CHECK (billing_period IN ('MONTH', 'DAY')),
    sort_order      integer      NOT NULL,
    CHECK ((price_cents IS NULL) = (currency IS NULL) AND (price_cents IS NULL) = (billing_period IS NULL))
);

CREATE TABLE plan_entitlement (
    plan_code   varchar(20) NOT NULL REFERENCES plan (code) ON DELETE CASCADE,
    key         varchar(60) NOT NULL CHECK (key ~ '^[a-z][a-z0-9_.]*$'),
    value_int   integer     CHECK (value_int >= 0),
    value_bool  boolean,
    PRIMARY KEY (plan_code, key),
    CHECK ((value_int IS NULL) <> (value_bool IS NULL))
);

CREATE TABLE subscription (
    id          uuid         PRIMARY KEY,
    user_id     uuid         NOT NULL REFERENCES app_user (id) ON DELETE CASCADE,
    plan_code   varchar(20)  NOT NULL REFERENCES plan (code),
    status      varchar(10)  NOT NULL CHECK (status IN ('ACTIVE', 'CANCELLED')),
    starts_at   timestamptz  NOT NULL,
    ends_at     timestamptz,
    source      varchar(10)  NOT NULL CHECK (source IN ('MANUAL', 'STORE', 'PSP')),
    created_at  timestamptz  NOT NULL,
    version     bigint       NOT NULL,
    CHECK (ends_at IS NULL OR ends_at > starts_at)
);

-- Uma assinatura ativa por usuário (vigência é checada por data na aplicação).
CREATE UNIQUE INDEX uq_subscription_active ON subscription (user_id) WHERE status = 'ACTIVE';

INSERT INTO plan (code, name, active, price_cents, currency, billing_period, sort_order) VALUES
    ('FREE',     'Grátis',      true, NULL, NULL,  NULL,    1),
    ('DAY_PASS', 'Passe diário', true, NULL, NULL,  NULL,    2),
    ('PRO',      'Pro',         true, 1990, 'BRL', 'MONTH', 3),
    ('PREMIUM',  'Premium',     true, 3490, 'BRL', 'MONTH', 4);

-- route.max_stops: FREE = 20 vem do PRD; PRO/PREMIUM/DAY_PASS são hipóteses a validar com o PO.
-- O teto técnico de 500 paradas por rota (di.routes.max-stops-per-route) vale para todos.
INSERT INTO plan_entitlement (plan_code, key, value_int, value_bool) VALUES
    ('FREE', 'route.max_stops', 20, NULL),
    ('FREE', 'import.csv', NULL, false),
    ('FREE', 'ocr.labels', NULL, false),
    ('FREE', 'finance.basic', NULL, false),
    ('FREE', 'history.days', 7, NULL),
    ('FREE', 'predictive.delivery', NULL, false),
    ('FREE', 'ai.copilot', NULL, false),

    ('DAY_PASS', 'route.max_stops', 200, NULL),
    ('DAY_PASS', 'import.csv', NULL, true),
    ('DAY_PASS', 'ocr.labels', NULL, true),
    ('DAY_PASS', 'finance.basic', NULL, false),
    ('DAY_PASS', 'history.days', 7, NULL),
    ('DAY_PASS', 'predictive.delivery', NULL, false),
    ('DAY_PASS', 'ai.copilot', NULL, false),

    ('PRO', 'route.max_stops', 200, NULL),
    ('PRO', 'import.csv', NULL, true),
    ('PRO', 'ocr.labels', NULL, true),
    ('PRO', 'finance.basic', NULL, true),
    ('PRO', 'history.days', 365, NULL),
    ('PRO', 'predictive.delivery', NULL, false),
    ('PRO', 'ai.copilot', NULL, false),

    ('PREMIUM', 'route.max_stops', 500, NULL),
    ('PREMIUM', 'import.csv', NULL, true),
    ('PREMIUM', 'ocr.labels', NULL, true),
    ('PREMIUM', 'finance.basic', NULL, true),
    ('PREMIUM', 'history.days', 365, NULL),
    ('PREMIUM', 'predictive.delivery', NULL, true),
    ('PREMIUM', 'ai.copilot', NULL, true);
