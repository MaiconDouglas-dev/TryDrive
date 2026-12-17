-- Recuperação de senha (CTO REVIEW 009, M6): token opaco de uso único, guardado só como hash SHA-256.
CREATE TABLE password_reset_token (
    id          uuid         PRIMARY KEY,
    user_id     uuid         NOT NULL REFERENCES app_user (id) ON DELETE CASCADE,
    token_hash  varchar(64)  NOT NULL CHECK (length(token_hash) = 64),
    created_at  timestamptz  NOT NULL,
    expires_at  timestamptz  NOT NULL,
    used_at     timestamptz,
    CONSTRAINT uq_password_reset_token_hash UNIQUE (token_hash),
    CONSTRAINT ck_password_reset_token_expiry CHECK (expires_at > created_at)
);

CREATE INDEX ix_password_reset_token_user_open ON password_reset_token (user_id) WHERE used_at IS NULL;
CREATE INDEX ix_password_reset_token_expires ON password_reset_token (expires_at);

-- Redefinir a senha revoga todas as sessões do usuário com um motivo próprio.
ALTER TABLE refresh_token DROP CONSTRAINT refresh_token_revoke_reason_check;
ALTER TABLE refresh_token ADD CONSTRAINT ck_refresh_token_revoke_reason CHECK (revoke_reason IN
    ('ROTATED', 'LOGOUT', 'LOGOUT_ALL', 'REUSE_DETECTED', 'USER_INACTIVE', 'PASSWORD_RESET'));
