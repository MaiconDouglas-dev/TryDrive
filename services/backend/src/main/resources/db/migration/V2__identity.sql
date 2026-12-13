-- V2: módulo identity (ADR-0007). E-mail é normalizado (trim + minúsculas) pela aplicação.

CREATE TABLE app_user (
    id                uuid         PRIMARY KEY,
    email             varchar(254) NOT NULL,
    password_hash     varchar(255) NOT NULL,
    status            varchar(20)  NOT NULL CHECK (status IN ('ACTIVE', 'DISABLED')),
    email_verified_at timestamptz,
    created_at        timestamptz  NOT NULL,
    updated_at        timestamptz  NOT NULL,
    version           bigint       NOT NULL,
    CONSTRAINT uq_app_user_email UNIQUE (email),
    CONSTRAINT ck_app_user_email_normalized CHECK (email = lower(btrim(email)))
);

-- Refresh tokens opacos: só o SHA-256 (hex) é armazenado, nunca o valor.
CREATE TABLE refresh_token (
    id            uuid         PRIMARY KEY,
    user_id       uuid         NOT NULL REFERENCES app_user (id) ON DELETE CASCADE,
    family_id     uuid         NOT NULL,
    token_hash    varchar(64)  NOT NULL CHECK (length(token_hash) = 64),
    device_label  varchar(100),
    issued_at     timestamptz  NOT NULL,
    expires_at    timestamptz  NOT NULL,
    revoked_at    timestamptz,
    revoke_reason varchar(20)  CHECK (revoke_reason IN ('ROTATED', 'LOGOUT', 'LOGOUT_ALL', 'REUSE_DETECTED', 'USER_INACTIVE')),
    replaced_by   uuid,
    version       bigint       NOT NULL,
    CONSTRAINT uq_refresh_token_hash UNIQUE (token_hash),
    CONSTRAINT ck_refresh_token_expiry CHECK (expires_at > issued_at),
    CONSTRAINT ck_refresh_token_revocation CHECK ((revoked_at IS NULL) = (revoke_reason IS NULL))
);

CREATE INDEX ix_refresh_token_family ON refresh_token (family_id);
CREATE INDEX ix_refresh_token_user_active ON refresh_token (user_id) WHERE revoked_at IS NULL;
