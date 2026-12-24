-- ADR-0011 (US-1218): a confirmação do lote guarda a tentativa vencedora: a chave (Idempotency-Key), a versão que a
-- pessoa revisou e a política de duplicidade. Usuário, lote e rota já estão na linha.
-- Aditiva: lotes confirmados antes desta versão ficam com os três campos nulos (tentativa desconhecida).
ALTER TABLE import_batch
    ADD COLUMN commit_key     varchar(100),
    ADD COLUMN commit_version bigint,
    ADD COLUMN commit_policy  varchar(10);

ALTER TABLE import_batch
    ADD CONSTRAINT ck_import_batch_commit_intent
        CHECK (num_nonnulls(commit_key, commit_version, commit_policy) IN (0, 3));
