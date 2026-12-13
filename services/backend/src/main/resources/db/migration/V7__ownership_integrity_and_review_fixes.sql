-- CTO REVIEW 002.
-- Item 7: o banco garante que filho e pai têm o MESMO dono (FKs compostas com user_id), além do filtro da aplicação.
-- Item 4: base do agrupamento da parada; item 1/4: linha marcada para não agrupar; item 8: impressão do pedido.

-- Chaves candidatas (id, dono) para servir de alvo das FKs compostas.
ALTER TABLE vehicle      ADD CONSTRAINT uq_vehicle_owner      UNIQUE (id, user_id);
ALTER TABLE import_batch ADD CONSTRAINT uq_import_batch_owner UNIQUE (id, user_id);
ALTER TABLE route        ADD CONSTRAINT uq_route_owner        UNIQUE (id, user_id);
ALTER TABLE stop         ADD CONSTRAINT uq_stop_owner         UNIQUE (id, route_id, user_id);
ALTER TABLE parcel       ADD CONSTRAINT uq_parcel_owner       UNIQUE (id, user_id);

-- Linha de importação pertence ao mesmo dono do lote.
ALTER TABLE import_line DROP CONSTRAINT import_line_batch_id_fkey;
ALTER TABLE import_line ADD CONSTRAINT fk_import_line_batch_owner
    FOREIGN KEY (batch_id, user_id) REFERENCES import_batch (id, user_id) ON DELETE CASCADE;

-- Lote só pode ser marcado como usado por rota do mesmo dono.
ALTER TABLE import_batch DROP CONSTRAINT import_batch_committed_route_id_fkey;
ALTER TABLE import_batch ADD CONSTRAINT fk_import_batch_committed_route_owner
    FOREIGN KEY (committed_route_id, user_id) REFERENCES route (id, user_id) ON DELETE SET NULL (committed_route_id);

-- Rota usa veículo do mesmo dono.
ALTER TABLE route DROP CONSTRAINT route_vehicle_id_fkey;
ALTER TABLE route ADD CONSTRAINT fk_route_vehicle_owner
    FOREIGN KEY (vehicle_id, user_id) REFERENCES vehicle (id, user_id);

-- Parada pertence a rota do mesmo dono.
ALTER TABLE stop DROP CONSTRAINT stop_route_id_fkey;
ALTER TABLE stop ADD CONSTRAINT fk_stop_route_owner
    FOREIGN KEY (route_id, user_id) REFERENCES route (id, user_id) ON DELETE CASCADE;

-- Encomenda pertence à parada, que pertence à MESMA rota e ao mesmo dono (fecha a triangulação parcel→route).
ALTER TABLE parcel DROP CONSTRAINT parcel_stop_id_fkey;
ALTER TABLE parcel DROP CONSTRAINT parcel_route_id_fkey;
ALTER TABLE parcel ADD CONSTRAINT fk_parcel_stop_route_owner
    FOREIGN KEY (stop_id, route_id, user_id) REFERENCES stop (id, route_id, user_id) ON DELETE CASCADE;

-- Origem da encomenda: lote do mesmo dono (vira nulo se o lote for expurgado pela retenção).
ALTER TABLE parcel DROP CONSTRAINT parcel_import_batch_id_fkey;
ALTER TABLE parcel ADD CONSTRAINT fk_parcel_import_batch_owner
    FOREIGN KEY (import_batch_id, user_id) REFERENCES import_batch (id, user_id) ON DELETE SET NULL (import_batch_id);

-- Evento pertence a encomenda do mesmo dono.
ALTER TABLE delivery_event DROP CONSTRAINT delivery_event_parcel_id_fkey;
ALTER TABLE delivery_event ADD CONSTRAINT fk_delivery_event_parcel_owner
    FOREIGN KEY (parcel_id, user_id) REFERENCES parcel (id, user_id) ON DELETE CASCADE;

-- Item 4: por que as encomendas estão juntas (textual = indicação preliminar).
ALTER TABLE stop ADD COLUMN grouping_basis varchar(20) NOT NULL DEFAULT 'SINGLE'
    CHECK (grouping_basis IN ('TEXTUAL_KEY', 'SINGLE'));
UPDATE stop SET grouping_basis = 'TEXTUAL_KEY' WHERE stop_key IS NOT NULL;

-- Item 4: o usuário pode tirar uma linha do agrupamento automático.
ALTER TABLE import_line ADD COLUMN standalone boolean NOT NULL DEFAULT false;

-- Item 8: conteúdo do pedido, para distinguir repetição de reaproveitamento indevido da chave.
ALTER TABLE delivery_event ADD COLUMN request_fingerprint varchar(64)
    CHECK (request_fingerprint IS NULL OR request_fingerprint ~ '^[0-9a-f]{64}$');
-- Eventos antigos com chave não têm o conteúdo original: recebem uma impressão única (não repetíveis).
UPDATE delivery_event SET request_fingerprint = encode(sha256(convert_to('legacy|' || id::text, 'UTF8')), 'hex')
 WHERE idempotency_key IS NOT NULL;
ALTER TABLE delivery_event ADD CONSTRAINT ck_delivery_event_key_has_fingerprint
    CHECK ((idempotency_key IS NULL) = (request_fingerprint IS NULL));
