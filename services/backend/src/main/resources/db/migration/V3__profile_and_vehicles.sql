-- Ciclo 3: perfil do entregador (US-301) e veículos (US-302). Dados sempre isolados por user_id.

CREATE TABLE user_profile (
    user_id                 uuid         PRIMARY KEY REFERENCES app_user (id) ON DELETE CASCADE,
    display_name            varchar(80),
    base_city               varchar(100),
    platforms               varchar(40)[] NOT NULL DEFAULT '{}',
    nav_app                 varchar(20)  NOT NULL CHECK (nav_app IN ('GOOGLE_MAPS', 'WAZE', 'APPLE_MAPS', 'ASK')),
    locale                  varchar(10)  NOT NULL CHECK (locale IN ('pt-BR', 'en-US', 'es')),
    theme                   varchar(10)  NOT NULL CHECK (theme IN ('SYSTEM', 'LIGHT', 'DARK')),
    default_service_time_s  integer      NOT NULL CHECK (default_service_time_s BETWEEN 0 AND 3600),
    created_at              timestamptz  NOT NULL,
    updated_at              timestamptz  NOT NULL,
    version                 bigint       NOT NULL
);

CREATE TABLE vehicle (
    id                          uuid          PRIMARY KEY,
    user_id                     uuid          NOT NULL REFERENCES app_user (id) ON DELETE CASCADE,
    type                        varchar(20)   NOT NULL CHECK (type IN ('MOTORCYCLE', 'CAR', 'UTILITY', 'VAN', 'OTHER')),
    name                        varchar(60)   NOT NULL CHECK (length(btrim(name)) > 0),
    fuel_type                   varchar(20)   NOT NULL
        CHECK (fuel_type IN ('GASOLINE', 'ETHANOL', 'FLEX', 'DIESEL', 'CNG', 'ELECTRIC', 'OTHER')),
    -- km por unidade de energia: litro, m³ (GNV) ou kWh (elétrico)
    consumption_km_per_unit     numeric(6, 2) CHECK (consumption_km_per_unit > 0 AND consumption_km_per_unit <= 200),
    fuel_price_cents            integer       CHECK (fuel_price_cents BETWEEN 1 AND 50000),
    -- custo/km informado pelo usuário (ex.: incluindo manutenção); prevalece sobre o calculado
    cost_per_km_override_cents  numeric(10, 2) CHECK (cost_per_km_override_cents > 0 AND cost_per_km_override_cents <= 100000),
    capacity_volume_l           integer       CHECK (capacity_volume_l BETWEEN 1 AND 100000),
    capacity_weight_kg          integer       CHECK (capacity_weight_kg BETWEEN 1 AND 50000),
    archived_at                 timestamptz,
    created_at                  timestamptz   NOT NULL,
    updated_at                  timestamptz   NOT NULL,
    version                     bigint        NOT NULL
);

CREATE INDEX ix_vehicle_user_active ON vehicle (user_id) WHERE archived_at IS NULL;
