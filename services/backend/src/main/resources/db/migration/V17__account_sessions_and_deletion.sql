-- Ciclo 3.1.4 (CTO REVIEW 010): sessões revogáveis de verdade, autenticação recente e exclusão de conta.

-- 1) Sessão = família de refresh tokens de um login. O access token carrega o id da sessão (claim "sid") e cada
--    requisição autenticada confere que a sessão e a conta continuam ativas: logout, "sair de todos", troca e
--    redefinição de senha, revogação de um aparelho e exclusão de conta derrubam também os access tokens já emitidos.
CREATE TABLE auth_session (
    id                  uuid          PRIMARY KEY, -- = refresh_token.family_id
    user_id             uuid          NOT NULL REFERENCES app_user (id) ON DELETE CASCADE,
    device_label        varchar(100),
    platform            varchar(10)   CHECK (platform IN ('ANDROID', 'IOS', 'OTHER')),
    created_at          timestamptz   NOT NULL,
    last_seen_at        timestamptz   NOT NULL, -- atualizado na renovação (não a cada requisição)
    reauthenticated_at  timestamptz,            -- última prova de posse da conta nesta sessão (login conta)
    revoked_at          timestamptz,
    revoke_reason       varchar(20),
    version             bigint        NOT NULL DEFAULT 0,
    CONSTRAINT ck_auth_session_revocation CHECK ((revoked_at IS NULL) = (revoke_reason IS NULL)),
    CONSTRAINT ck_auth_session_revoke_reason CHECK (revoke_reason IN ('LOGOUT', 'LOGOUT_ALL', 'REUSE_DETECTED',
        'USER_INACTIVE', 'PASSWORD_RESET', 'PASSWORD_CHANGED', 'REVOKED_BY_USER', 'ACCOUNT_DELETION', 'EXPIRED'))
);

CREATE INDEX ix_auth_session_user_active ON auth_session (user_id, last_seen_at DESC) WHERE revoked_at IS NULL;

-- Sessões abertas antes desta versão: uma linha por família ainda ativa. Os access tokens antigos não têm "sid" e
-- passam a ser recusados (401); o app renova com o refresh e recebe um access token novo, já com "sid".
INSERT INTO auth_session (id, user_id, device_label, created_at, last_seen_at)
SELECT family_id, user_id, max(device_label), min(issued_at), max(issued_at)
FROM refresh_token
WHERE revoked_at IS NULL AND expires_at > now()
GROUP BY family_id, user_id;

ALTER TABLE refresh_token DROP CONSTRAINT ck_refresh_token_revoke_reason;
ALTER TABLE refresh_token ADD CONSTRAINT ck_refresh_token_revoke_reason CHECK (revoke_reason IN
    ('ROTATED', 'LOGOUT', 'LOGOUT_ALL', 'REUSE_DETECTED', 'USER_INACTIVE', 'PASSWORD_RESET', 'PASSWORD_CHANGED',
     'REVOKED_BY_USER', 'ACCOUNT_DELETION'));

-- 2) Conta com exclusão pedida: bloqueada (não entra, não renova, access tokens recusados) até os dados saírem.
ALTER TABLE app_user DROP CONSTRAINT app_user_status_check;
ALTER TABLE app_user ADD CONSTRAINT ck_app_user_status CHECK (status IN ('ACTIVE', 'DISABLED', 'DELETION_PENDING'));

-- 3) Pedido de exclusão. Sem FK para app_user: a linha sobrevive à exclusão como comprovante de que o pedido foi
--    cumprido, e não guarda e-mail nem nenhum outro dado da conta (só o id aleatório e datas). Prazo de guarda
--    deste comprovante: decisão jurídica pendente (docs/security/PRIVACY_BY_DESIGN.md).
CREATE TABLE account_deletion (
    id                uuid          PRIMARY KEY,
    user_id           uuid          NOT NULL,
    status            varchar(20)   NOT NULL CHECK (status IN ('PENDING', 'COMPLETED')),
    requested_at      timestamptz   NOT NULL,
    purge_after       timestamptz   NOT NULL,
    completed_at      timestamptz,
    attempts          integer       NOT NULL DEFAULT 0,
    -- Revogação do vínculo na Apple (TN3194): exige credenciais de servidor que ainda não existem.
    apple_revocation  varchar(20)   NOT NULL CHECK (apple_revocation IN
        ('NOT_APPLICABLE', 'REVOKED', 'NOT_CONFIGURED', 'FAILED')),
    CONSTRAINT uq_account_deletion_user UNIQUE (user_id),
    CONSTRAINT ck_account_deletion_completed CHECK ((status = 'COMPLETED') = (completed_at IS NOT NULL))
);

CREATE INDEX ix_account_deletion_due ON account_deletion (purge_after) WHERE status = 'PENDING';
