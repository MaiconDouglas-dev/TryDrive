-- V1: extensões exigidas pelo modelo de dados (docs/architecture/DATA_MODEL.md).
-- Tabelas de domínio entram nas migrações de cada módulo, quando o módulo for implementado.

CREATE EXTENSION IF NOT EXISTS postgis;  -- geography(Point,4326) para endereços e localização
CREATE EXTENSION IF NOT EXISTS citext;   -- e-mail case-insensitive em app_user
