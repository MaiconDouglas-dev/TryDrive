-- Ciclo 5: rotas, paradas, encomendas, versões da sequência e histórico de entregas (US-404, US-501 a US-504).
-- Coordenadas em numeric(9,6) (lat/lng); o tipo geography entra quando houver consulta espacial.

CREATE TABLE route (
    id                  uuid          PRIMARY KEY,
    user_id             uuid          NOT NULL REFERENCES app_user (id) ON DELETE CASCADE,
    service_date        date          NOT NULL,
    name                varchar(80)   NOT NULL CHECK (length(btrim(name)) > 0),
    vehicle_id          uuid          REFERENCES vehicle (id),
    start_lat           numeric(9, 6) CHECK (start_lat BETWEEN -90 AND 90),
    start_lng           numeric(9, 6) CHECK (start_lng BETWEEN -180 AND 180),
    start_label         varchar(120),
    end_mode            varchar(20)   NOT NULL CHECK (end_mode IN ('RETURN_TO_START', 'FIXED_END', 'OPEN')),
    end_lat             numeric(9, 6) CHECK (end_lat BETWEEN -90 AND 90),
    end_lng             numeric(9, 6) CHECK (end_lng BETWEEN -180 AND 180),
    end_label           varchar(120),
    current_version_id  uuid,
    archived_at         timestamptz,
    created_at          timestamptz   NOT NULL,
    updated_at          timestamptz   NOT NULL,
    version             bigint        NOT NULL,
    CHECK ((start_lat IS NULL) = (start_lng IS NULL)),
    CHECK ((end_lat IS NULL) = (end_lng IS NULL)),
    CHECK ((end_mode = 'FIXED_END') = (end_lat IS NOT NULL))
);

CREATE INDEX ix_route_user_date ON route (user_id, service_date DESC) WHERE archived_at IS NULL;

CREATE TABLE stop (
    id               uuid         PRIMARY KEY,
    route_id         uuid         NOT NULL REFERENCES route (id) ON DELETE CASCADE,
    user_id          uuid         NOT NULL REFERENCES app_user (id) ON DELETE CASCADE,
    stop_key         varchar(400),
    street           varchar(300),
    number           varchar(30),
    district         varchar(300),
    city             varchar(300),
    state            varchar(2)   CHECK (state ~ '^[A-Z]{2}$'),
    postal_code      varchar(8)   CHECK (postal_code ~ '^[0-9]{8}$'),
    priority         varchar(10)  NOT NULL CHECK (priority IN ('NORMAL', 'HIGH', 'URGENT')),
    locked_position  integer      CHECK (locked_position >= 1),
    window_start     time,
    window_end       time,
    service_time_s   integer      CHECK (service_time_s BETWEEN 0 AND 3600),
    notes            varchar(500),
    created_at       timestamptz  NOT NULL,
    updated_at       timestamptz  NOT NULL,
    version          bigint       NOT NULL,
    CHECK ((window_start IS NULL) = (window_end IS NULL)),
    CHECK (window_start IS NULL OR window_start < window_end)
);

CREATE INDEX ix_stop_route ON stop (route_id);
CREATE UNIQUE INDEX uq_stop_route_key ON stop (route_id, stop_key) WHERE stop_key IS NOT NULL;
CREATE UNIQUE INDEX uq_stop_route_locked ON stop (route_id, locked_position) WHERE locked_position IS NOT NULL;

CREATE TABLE parcel (
    id               uuid         PRIMARY KEY,
    stop_id          uuid         NOT NULL REFERENCES stop (id) ON DELETE CASCADE,
    route_id         uuid         NOT NULL REFERENCES route (id) ON DELETE CASCADE,
    user_id          uuid         NOT NULL REFERENCES app_user (id) ON DELETE CASCADE,
    external_id      varchar(60),
    complement       varchar(300),
    status           varchar(12)  NOT NULL
        CHECK (status IN ('PENDING', 'EN_ROUTE', 'AT_STOP', 'DELIVERED', 'FAILED', 'RESCHEDULED', 'CANCELLED')),
    failure_reason   varchar(30),
    import_batch_id  uuid         REFERENCES import_batch (id) ON DELETE SET NULL,
    import_line_no   integer,
    created_at       timestamptz  NOT NULL,
    updated_at       timestamptz  NOT NULL,
    version          bigint       NOT NULL,
    CHECK (status <> 'FAILED' OR failure_reason IS NOT NULL)
);

CREATE INDEX ix_parcel_stop ON parcel (stop_id);
CREATE INDEX ix_parcel_route ON parcel (route_id);

CREATE TABLE route_version (
    id          uuid         PRIMARY KEY,
    route_id    uuid         NOT NULL REFERENCES route (id) ON DELETE CASCADE,
    number      integer      NOT NULL CHECK (number >= 1),
    kind        varchar(20)  NOT NULL CHECK (kind IN ('IMPORT', 'MANUAL', 'OPTIMIZED', 'REOPTIMIZED')),
    quality     varchar(25)  NOT NULL CHECK (quality IN ('MANUAL', 'OPTIMAL', 'FEASIBLE_APPROXIMATE', 'INFEASIBLE')),
    created_at  timestamptz  NOT NULL,
    CONSTRAINT uq_route_version_number UNIQUE (route_id, number)
);

CREATE TABLE route_version_stop (
    version_id  uuid    NOT NULL REFERENCES route_version (id) ON DELETE CASCADE,
    seq         integer NOT NULL CHECK (seq >= 0),
    stop_id     uuid    NOT NULL REFERENCES stop (id) ON DELETE CASCADE,
    PRIMARY KEY (version_id, seq),
    CONSTRAINT uq_route_version_stop UNIQUE (version_id, stop_id)
);

ALTER TABLE route ADD CONSTRAINT fk_route_current_version
    FOREIGN KEY (current_version_id) REFERENCES route_version (id) DEFERRABLE INITIALLY DEFERRED;

CREATE TABLE delivery_event (
    id               uuid          PRIMARY KEY,
    parcel_id        uuid          NOT NULL REFERENCES parcel (id) ON DELETE CASCADE,
    user_id          uuid          NOT NULL REFERENCES app_user (id) ON DELETE CASCADE,
    from_status      varchar(12)   NOT NULL,
    to_status        varchar(12)   NOT NULL,
    reason           varchar(30),
    device_time      timestamptz   NOT NULL,
    server_time      timestamptz   NOT NULL,
    lat              numeric(9, 6) CHECK (lat BETWEEN -90 AND 90),
    lng              numeric(9, 6) CHECK (lng BETWEEN -180 AND 180),
    idempotency_key  varchar(100)
);

CREATE INDEX ix_delivery_event_parcel ON delivery_event (parcel_id, server_time);
CREATE UNIQUE INDEX uq_delivery_event_idempotency ON delivery_event (user_id, idempotency_key)
    WHERE idempotency_key IS NOT NULL;

ALTER TABLE import_batch
    ADD COLUMN committed_route_id uuid REFERENCES route (id) ON DELETE SET NULL,
    ADD COLUMN committed_at timestamptz;
