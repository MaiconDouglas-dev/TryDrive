-- V8: base de geocodificação própria a partir do CNEFE 2022 (IBGE) — ciclo 2.4, CTO REVIEW 004 (§6 de
-- docs/research/GEOCODING_RESEARCH.md).
-- Schema SEPARADO ("geo") para dados geográficos PÚBLICOS. Nenhuma chave estrangeira para tabelas de usuários: recarregar o
-- CNEFE nunca toca em dado pessoal, e endereços de destinatários nunca entram aqui.
-- As tabelas nascem vazias: a carga é feita por infrastructure/geocoding/load-cnefe.sh, fora da migração.

CREATE EXTENSION IF NOT EXISTS pg_trgm;  -- busca aproximada de nomes de logradouro

CREATE SCHEMA IF NOT EXISTS geo;

-- Procedência de cada carga (arquivo, hash, linhas) para auditoria e para saber o que está carregado.
CREATE TABLE geo.cnefe_load (
    id           bigserial PRIMARY KEY,
    source_file  text        NOT NULL,
    sha256       char(64)    NOT NULL,
    municipio    integer     NOT NULL,
    rows_read    integer     NOT NULL,
    loaded_at    timestamptz NOT NULL DEFAULT now()
);

-- Municípios cobertos pela base carregada (fora daqui ⇒ OUT_OF_COVERAGE, nunca palpite).
CREATE TABLE geo.coverage_municipality (
    municipio  integer PRIMARY KEY,     -- código IBGE de 7 dígitos
    name_key   text    NOT NULL,        -- nome dobrado (sem acento, maiúsculo)
    uf         char(2) NOT NULL
);
CREATE INDEX coverage_municipality_name_idx ON geo.coverage_municipality (name_key);

-- Logradouros distintos por município. A busca aproximada acontece aqui (conjunto pequeno), não nos endereços.
CREATE TABLE geo.cnefe_street (
    id          bigserial PRIMARY KEY,
    municipio   integer NOT NULL REFERENCES geo.coverage_municipality (municipio),
    tipo        text    NOT NULL,       -- NOM_TIPO_SEGLOGR (RUA, AVENIDA…)
    titulo      text    NOT NULL,       -- NOM_TITULO_SEGLOGR (DOUTOR…), '' se não houver
    nome        text    NOT NULL,       -- NOM_SEGLOGR
    full_key    text    NOT NULL,       -- "RUA DOUTOR WALTER PEREIRA DE QUEIROZ" (mesma dobra de AddressText.streetKey)
    name_key    text    NOT NULL,       -- "WALTER PEREIRA DE QUEIROZ" (para quem não digita tipo/título)
    addresses   integer NOT NULL,
    CONSTRAINT cnefe_street_uq UNIQUE (municipio, tipo, titulo, nome)
);
CREATE INDEX cnefe_street_full_trgm ON geo.cnefe_street USING gin (full_key gin_trgm_ops);
CREATE INDEX cnefe_street_name_trgm ON geo.cnefe_street USING gin (name_key gin_trgm_ops);
CREATE INDEX cnefe_street_exact_idx ON geo.cnefe_street (municipio, name_key);

-- Um ponto por número de logradouro (apartamentos e espécies do mesmo número agregados).
-- nv_best = melhor NV_GEO_COORD entre os pontos usados: 1–2 imóvel, 3 imóvel estimado, 4 face de quadra,
-- 5 localidade, 6 setor. Só níveis 1–3 contam como "imóvel"; o ponto é o centroide dos pontos do melhor nível.
CREATE TABLE geo.cnefe_building (
    id          bigserial PRIMARY KEY,
    street_id   bigint   NOT NULL REFERENCES geo.cnefe_street (id) ON DELETE CASCADE,
    numero      integer,                -- NULL = sem número (SN)
    modificador text     NOT NULL,      -- DSC_MODIFICADOR ('' se não houver)
    cep         char(8),
    localidade  text,
    units       integer  NOT NULL,      -- registros agregados (apartamentos, lojas…)
    nv_best     smallint NOT NULL CHECK (nv_best BETWEEN 1 AND 6),
    geom        geography(Point, 4326) NOT NULL
);
CREATE INDEX cnefe_building_street_num_idx ON geo.cnefe_building (street_id, numero);
CREATE INDEX cnefe_building_cep_num_idx ON geo.cnefe_building (cep, numero);
CREATE INDEX cnefe_building_geom_idx ON geo.cnefe_building USING gist (geom);
