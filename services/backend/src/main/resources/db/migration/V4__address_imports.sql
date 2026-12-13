-- Ciclo 4: importação de endereços por colagem (US-401, US-403, US-404).
-- Linhas nunca são apagadas pela revisão: "ignorar" é uma resolução explícita.
-- Contém endereços de destinatários: dado pessoal (LGPD). Retenção a definir (docs/security/LGPD_REQUIREMENTS.md).

CREATE TABLE import_batch (
    id          uuid        PRIMARY KEY,
    user_id     uuid        NOT NULL REFERENCES app_user (id) ON DELETE CASCADE,
    source      varchar(20) NOT NULL CHECK (source IN ('PASTE')),
    line_count  integer     NOT NULL CHECK (line_count BETWEEN 1 AND 500),
    created_at  timestamptz NOT NULL,
    updated_at  timestamptz NOT NULL,
    version     bigint      NOT NULL
);

CREATE INDEX ix_import_batch_user ON import_batch (user_id, created_at DESC);

CREATE TABLE import_line (
    id                      uuid          PRIMARY KEY,
    batch_id                uuid          NOT NULL REFERENCES import_batch (id) ON DELETE CASCADE,
    user_id                 uuid          NOT NULL REFERENCES app_user (id) ON DELETE CASCADE,
    line_no                 integer       NOT NULL CHECK (line_no >= 1),
    raw_text                varchar(300)  NOT NULL,
    too_long                boolean       NOT NULL,
    street                  varchar(300),
    number                  varchar(30),
    complement              varchar(300),
    district                varchar(300),
    city                    varchar(300),
    state                   varchar(2)    CHECK (state ~ '^[A-Z]{2}$'),
    postal_code             varchar(8)    CHECK (postal_code ~ '^[0-9]{8}$'),
    parcel_id               varchar(60),
    unparsed                varchar(300),
    street_type_recognized  boolean       NOT NULL,
    invalid_postal_code     boolean       NOT NULL,
    issues                  varchar(30)[] NOT NULL DEFAULT '{}',
    resolution              varchar(10)   NOT NULL CHECK (resolution IN ('PENDING', 'ACCEPTED', 'FIXED', 'IGNORED')),
    stop_group              integer,
    CONSTRAINT uq_import_line_no UNIQUE (batch_id, line_no)
);
