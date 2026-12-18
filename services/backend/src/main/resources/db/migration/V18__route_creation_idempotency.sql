-- CTO REVIEW 011-R1, item 1: criação de rota idempotente por intenção.
-- O app envia uma Idempotency-Key por intenção de criar; repetir a chave com o mesmo pedido devolve a mesma rota,
-- inclusive quando a primeira resposta se perdeu. O índice único decide a corrida entre tentativas concorrentes.
ALTER TABLE route
    ADD COLUMN idempotency_key     varchar(100),
    ADD COLUMN request_fingerprint varchar(64);

ALTER TABLE route
    ADD CONSTRAINT ck_route_idempotency CHECK ((idempotency_key IS NULL) = (request_fingerprint IS NULL));

CREATE UNIQUE INDEX uq_route_idempotency ON route (user_id, idempotency_key)
    WHERE idempotency_key IS NOT NULL;
