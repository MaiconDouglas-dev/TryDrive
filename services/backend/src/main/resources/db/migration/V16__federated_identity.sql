-- Login com Google e Apple (CTO REVIEW 009, M7). O backend continua sendo a autoridade das contas e sessões:
-- a identidade externa só aponta para um app_user; os tokens emitidos são sempre os do TryDrive.

-- Conta criada por login social pode não ter senha (até o titular definir uma pela recuperação de senha).
ALTER TABLE app_user ALTER COLUMN password_hash DROP NOT NULL;

-- Identificada pelo "sub" estável do provedor, nunca pelo e-mail (e-mail muda; Apple pode usar e-mail privado).
CREATE TABLE external_identity (
    id                   uuid          PRIMARY KEY,
    user_id              uuid          NOT NULL REFERENCES app_user (id) ON DELETE CASCADE,
    provider             varchar(20)   NOT NULL CHECK (provider IN ('GOOGLE', 'APPLE')),
    subject              varchar(255)  NOT NULL,
    private_relay_email  boolean       NOT NULL DEFAULT false,
    created_at           timestamptz   NOT NULL,
    last_login_at        timestamptz   NOT NULL,
    CONSTRAINT uq_external_identity_subject UNIQUE (provider, subject),
    CONSTRAINT uq_external_identity_user_provider UNIQUE (user_id, provider)
);

-- Nonce de uso único emitido pelo servidor e embutido no ID token (Apple). Só o hash é guardado.
CREATE TABLE federated_nonce (
    nonce_hash  varchar(64)  PRIMARY KEY CHECK (length(nonce_hash) = 64),
    created_at  timestamptz  NOT NULL,
    expires_at  timestamptz  NOT NULL,
    used_at     timestamptz,
    CONSTRAINT ck_federated_nonce_expiry CHECK (expires_at > created_at)
);

CREATE INDEX ix_federated_nonce_expires ON federated_nonce (expires_at);

-- Proteção contra replay: cada ID token (hash) só pode ser trocado por uma sessão uma vez, até vencer.
CREATE TABLE federated_token_use (
    token_hash  varchar(64)  PRIMARY KEY CHECK (length(token_hash) = 64),
    provider    varchar(20)  NOT NULL,
    used_at     timestamptz  NOT NULL,
    expires_at  timestamptz  NOT NULL
);

CREATE INDEX ix_federated_token_use_expires ON federated_token_use (expires_at);
