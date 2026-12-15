-- V10 (ciclo 2.5.2–2.5.3, CTO REVIEW 005): resolução geográfica das linhas importadas, candidatos, memória privada de
-- localização, coordenadas/agrupamento confirmado nas paradas e revisão da rota mantida pelo banco.

-- ---------- 1. Resolução geográfica de cada linha importada ----------
ALTER TABLE import_line ADD CONSTRAINT uq_import_line_owner UNIQUE (id, user_id);

ALTER TABLE import_line
    ADD COLUMN geo_status     varchar(20)   NOT NULL DEFAULT 'PENDING'
        CHECK (geo_status IN ('PENDING', 'PROCESSING', 'LOCATED', 'NEEDS_REVIEW', 'AMBIGUOUS', 'NOT_FOUND',
                              'OUT_OF_COVERAGE', 'MANUAL', 'IGNORED')),
    ADD COLUMN geo_lat        numeric(9, 6) CHECK (geo_lat BETWEEN -90 AND 90),
    ADD COLUMN geo_lng        numeric(9, 6) CHECK (geo_lng BETWEEN -180 AND 180),
    ADD COLUMN geo_precision  varchar(20),
    ADD COLUMN geo_confidence numeric(4, 3) CHECK (geo_confidence BETWEEN 0 AND 1),
    ADD COLUMN geo_source     varchar(12)   CHECK (geo_source IN ('GEOCODER', 'CANDIDATE', 'MANUAL', 'MEMORY')),
    ADD COLUMN geo_reasons    varchar(40)[] NOT NULL DEFAULT '{}',
    ADD COLUMN geo_provider   varchar(40),
    ADD COLUMN geo_dataset    varchar(200),
    ADD COLUMN geo_entrance   varchar(200),
    ADD COLUMN geo_snap_m     numeric(9, 1),
    ADD COLUMN geo_input_key  varchar(64),       -- hash dos campos de endereço usados: mudou o endereço, o resultado caduca
    ADD COLUMN geo_attempts   integer       NOT NULL DEFAULT 0,
    ADD COLUMN geo_error      varchar(30),
    ADD COLUMN geo_claimed_at timestamptz,
    ADD COLUMN geo_updated_at timestamptz,
    ADD CONSTRAINT ck_import_line_geo_point CHECK ((geo_lat IS NULL) = (geo_lng IS NULL)),
    ADD CONSTRAINT ck_import_line_located_has_point
        CHECK (geo_status NOT IN ('LOCATED', 'MANUAL') OR geo_lat IS NOT NULL);

-- Confirmação EXPLÍCITA do usuário de que esta linha pertence ao grupo (parada) em que o texto a colocou, quando a
-- geografia não basta para confirmar (CTO REVIEW 005, Missão 4).
ALTER TABLE import_line ADD COLUMN group_confirmed boolean NOT NULL DEFAULT false;

-- Linhas já ignoradas não serão geocodificadas; lotes já usados não entram na fila (o worker filtra).
UPDATE import_line SET geo_status = 'IGNORED' WHERE resolution = 'IGNORED';

CREATE INDEX ix_import_line_geo_queue ON import_line (geo_status, geo_claimed_at)
    WHERE geo_status IN ('PENDING', 'PROCESSING');

-- Candidatos apresentados ao usuário (dado pessoal derivado: mesmo dono da linha, apagados com ela).
CREATE TABLE import_line_candidate (
    line_id         uuid          NOT NULL,
    user_id         uuid          NOT NULL,
    rank            smallint      NOT NULL CHECK (rank >= 0),
    lat             numeric(9, 6) NOT NULL CHECK (lat BETWEEN -90 AND 90),
    lng             numeric(9, 6) NOT NULL CHECK (lng BETWEEN -180 AND 180),
    precision       varchar(20)   NOT NULL,
    confidence      numeric(4, 3) NOT NULL CHECK (confidence BETWEEN 0 AND 1),
    matched_street  varchar(300),
    matched_number  integer,
    postal_code     varchar(8),
    locality        varchar(300),
    reasons         varchar(40)[] NOT NULL DEFAULT '{}',
    provider        varchar(40)   NOT NULL,
    PRIMARY KEY (line_id, rank),
    CONSTRAINT fk_candidate_line_owner FOREIGN KEY (line_id, user_id)
        REFERENCES import_line (id, user_id) ON DELETE CASCADE
);

-- ---------- 2. Memória privada de localização (por usuário; nunca compartilhada) ----------
CREATE TABLE address_memory (
    id              uuid          PRIMARY KEY,
    user_id         uuid          NOT NULL REFERENCES app_user (id) ON DELETE CASCADE,
    address_key     varchar(400)  NOT NULL,      -- logradouro + número + CEP/cidade normalizados
    lat             numeric(9, 6) NOT NULL CHECK (lat BETWEEN -90 AND 90),
    lng             numeric(9, 6) NOT NULL CHECK (lng BETWEEN -180 AND 180),
    entrance        varchar(200),
    source          varchar(12)   NOT NULL CHECK (source IN ('CANDIDATE', 'MANUAL')),
    snap_m          numeric(9, 1),
    uses            integer       NOT NULL DEFAULT 0,
    created_at      timestamptz   NOT NULL,
    updated_at      timestamptz   NOT NULL,
    invalidated_at  timestamptz
);
CREATE UNIQUE INDEX uq_address_memory_active ON address_memory (user_id, address_key) WHERE invalidated_at IS NULL;

-- ---------- 3. Coordenadas e agrupamento confirmado nas paradas ----------
ALTER TABLE stop
    ADD COLUMN lat            numeric(9, 6) CHECK (lat BETWEEN -90 AND 90),
    ADD COLUMN lng            numeric(9, 6) CHECK (lng BETWEEN -180 AND 180),
    ADD COLUMN geo_precision  varchar(20),
    ADD COLUMN geo_source     varchar(12),
    ADD COLUMN entrance       varchar(200),
    ADD CONSTRAINT ck_stop_point CHECK ((lat IS NULL) = (lng IS NULL));
ALTER TABLE stop DROP CONSTRAINT stop_grouping_basis_check;
ALTER TABLE stop ADD CONSTRAINT stop_grouping_basis_check
    CHECK (grouping_basis IN ('TEXTUAL_KEY', 'SINGLE', 'GEO_CONFIRMED', 'USER_CONFIRMED'));

-- ---------- 4. Revisão da rota mantida pelo BANCO ----------
-- A versão JPA de route só muda quando a linha de route muda; paradas, encomendas, eventos e versões são filhos.
-- Qualquer escrita nesses filhos incrementa route.revision: é a proteção contra resultado de otimização obsoleto.
ALTER TABLE route ADD COLUMN revision bigint NOT NULL DEFAULT 0;

CREATE FUNCTION bump_route_revision() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    rid uuid;
BEGIN
    IF TG_TABLE_NAME = 'delivery_event' THEN
        SELECT route_id INTO rid FROM parcel WHERE id = COALESCE(NEW.parcel_id, OLD.parcel_id);
    ELSE
        rid := COALESCE(NEW.route_id, OLD.route_id);
    END IF;
    UPDATE route SET revision = revision + 1 WHERE id = rid;
    RETURN NULL;
END $$;

CREATE TRIGGER tr_stop_revision AFTER INSERT OR UPDATE OR DELETE ON stop
    FOR EACH ROW EXECUTE FUNCTION bump_route_revision();
CREATE TRIGGER tr_parcel_revision AFTER INSERT OR UPDATE OR DELETE ON parcel
    FOR EACH ROW EXECUTE FUNCTION bump_route_revision();
CREATE TRIGGER tr_delivery_event_revision AFTER INSERT ON delivery_event
    FOR EACH ROW EXECUTE FUNCTION bump_route_revision();
CREATE TRIGGER tr_route_version_revision AFTER INSERT ON route_version
    FOR EACH ROW EXECUTE FUNCTION bump_route_revision();

