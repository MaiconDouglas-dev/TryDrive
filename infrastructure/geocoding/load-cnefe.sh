#!/usr/bin/env bash
# Carrega arquivos municipais do CNEFE 2022 (IBGE) no schema "geo" do Postgres de DESENVOLVIMENTO (docker compose).
# Uso: infrastructure/geocoding/load-cnefe.sh infrastructure/geocoding/data/3550308_SAO_PAULO.zip [...]
# Pré-requisitos: `docker compose up -d postgres` e migrações aplicadas (V8 cria o schema geo; basta subir o backend
# uma vez). Recarregar o mesmo município substitui os dados dele (idempotente).
# Fonte: https://ftp.ibge.gov.br/Cadastro_Nacional_de_Enderecos_para_Fins_Estatisticos/Censo_Demografico_2022/Arquivos_CNEFE/
# Os arquivos ficam fora do Git (infrastructure/geocoding/data/). Dados públicos do IBGE, sem dados de moradores.
set -euo pipefail
cd "$(dirname "$0")/../.."

[[ $# -ge 1 ]] || { echo "uso: $0 <NNNNNNN_NOME.zip>..." >&2; exit 2; }
DB="${POSTGRES_DB:-delivery_intelligence}"
USER_DB="${POSTGRES_USER:-di_app}"
psql_() { docker compose exec -T postgres psql -v ON_ERROR_STOP=1 -q -U "$USER_DB" -d "$DB" "$@"; }
now() { python3 -c 'import time; print(time.time())'; }
elapsed() { python3 -c "print(f'{$(now) - $1:.1f}')"; }

psql_ -tAc "SELECT 1 FROM information_schema.schemata WHERE schema_name = 'geo'" | grep -q 1 \
  || { echo "schema geo não existe: aplique as migrações (suba o backend uma vez)" >&2; exit 1; }

psql_ <<'SQL'
CREATE UNLOGGED TABLE IF NOT EXISTS geo.cnefe_staging (
  cod_unico text, cod_uf text, cod_municipio text, cod_distrito text, cod_subdistrito text, cod_setor text,
  num_quadra text, num_face text, cep text, dsc_localidade text, nom_tipo text, nom_titulo text, nom_seglogr text,
  num_endereco text, dsc_modificador text, c1n text, c1v text, c2n text, c2v text, c3n text, c3v text, c4n text,
  c4v text, c5n text, c5v text, latitude text, longitude text, nv_geo_coord text, cod_especie text,
  dsc_estabelecimento text, ind_estab text, ind_const text, ind_finalidade text, cod_tipo_especie text);
SQL

for zip in "$@"; do
  base="$(basename "$zip" .zip)"
  [[ "$base" =~ ^([0-9]{7})_([A-Z_]+)$ ]] || { echo "nome inesperado: $base" >&2; exit 1; }
  municipio="${BASH_REMATCH[1]}"
  name_key="${BASH_REMATCH[2]//_/ }"
  sha="$(shasum -a 256 "$zip" | cut -c1-64)"
  csv="$(unzip -Z1 "$zip" | head -1)"
  echo "== $base (município $municipio)"

  t=$(now)
  psql_ -c "TRUNCATE geo.cnefe_staging"
  unzip -p "$zip" "$csv" | tr -d '\r' \
    | psql_ -c "\\copy geo.cnefe_staging FROM STDIN WITH (FORMAT csv, DELIMITER ';', HEADER true, QUOTE E'\\x01')"
  rows=$(psql_ -tAc "SELECT count(*) FROM geo.cnefe_staging")
  echo "  copy: $rows linhas em $(elapsed "$t") s"

  t=$(now)
  psql_ <<SQL
BEGIN;
INSERT INTO geo.coverage_municipality (municipio, name_key, uf) VALUES ($municipio, '$name_key', 'SP')
  ON CONFLICT (municipio) DO UPDATE SET name_key = EXCLUDED.name_key;
DELETE FROM geo.cnefe_street WHERE municipio = $municipio;   -- cascata apaga os números

INSERT INTO geo.cnefe_street (municipio, tipo, titulo, nome, full_key, name_key, addresses)
SELECT $municipio, tipo, titulo, nome,
       btrim(regexp_replace(upper(concat_ws(' ', tipo, nullif(titulo, ''), nome)), '[^A-Z0-9]+', ' ', 'g')),
       btrim(regexp_replace(upper(nome), '[^A-Z0-9]+', ' ', 'g')),
       n
FROM (SELECT nom_tipo AS tipo, coalesce(nom_titulo, '') AS titulo, nom_seglogr AS nome, count(*) AS n
      FROM geo.cnefe_staging
      WHERE cod_municipio = '$municipio' AND nom_seglogr IS NOT NULL AND nom_tipo IS NOT NULL
      GROUP BY 1, 2, 3) d;

-- Um ponto por (logradouro, número, KM?): centroide dos pontos do MELHOR nível de geocodificação daquele número.
WITH rows AS (
  SELECT st.id AS street_id,
         CASE WHEN upper(coalesce(s.dsc_modificador, '')) = 'SN' OR s.num_endereco IN ('', '0') THEN NULL
              ELSE nullif(regexp_replace(s.num_endereco, '[^0-9]', '', 'g'), '')::integer END AS numero,
         CASE WHEN upper(coalesce(s.dsc_modificador, '')) LIKE 'KM%' THEN 'KM' ELSE '' END AS modificador,
         s.cep, s.dsc_localidade, s.nv_geo_coord::smallint AS nv,
         s.longitude::double precision AS lon, s.latitude::double precision AS lat
  FROM geo.cnefe_staging s
  JOIN geo.cnefe_street st ON st.municipio = $municipio AND st.tipo = s.nom_tipo
       AND st.titulo = coalesce(s.nom_titulo, '') AND st.nome = s.nom_seglogr
  WHERE s.cod_municipio = '$municipio' AND s.latitude <> '' AND s.longitude <> ''
), ranked AS (
  SELECT *, min(nv) OVER (PARTITION BY street_id, numero, modificador) AS best FROM rows
)
INSERT INTO geo.cnefe_building (street_id, numero, modificador, cep, localidade, units, nv_best, geom)
SELECT street_id, numero, modificador,
       mode() WITHIN GROUP (ORDER BY cep), mode() WITHIN GROUP (ORDER BY dsc_localidade),
       count(*), min(best),
       ST_Centroid(ST_Collect(ST_MakePoint(lon, lat)) FILTER (WHERE nv = best))::geography
FROM ranked
GROUP BY street_id, numero, modificador;

INSERT INTO geo.cnefe_load (source_file, sha256, municipio, rows_read) VALUES ('$base.zip', '$sha', $municipio, $rows);
COMMIT;
SQL
  echo "  agregação: $(elapsed "$t") s"
done

t=$(now)
psql_ -c "TRUNCATE geo.cnefe_staging" -c "ANALYZE geo.cnefe_street" -c "ANALYZE geo.cnefe_building"
echo "== ANALYZE: $(elapsed "$t") s"
psql_ -c "SELECT municipio, count(*) AS ruas, sum(addresses) AS registros FROM geo.cnefe_street GROUP BY 1 ORDER BY 1" \
      -c "SELECT nv_best, count(*) AS numeros FROM geo.cnefe_building GROUP BY 1 ORDER BY 1" \
      -c "SELECT relname, pg_size_pretty(pg_total_relation_size(c.oid)) AS tamanho FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = 'geo' AND relkind = 'r' ORDER BY pg_total_relation_size(c.oid) DESC"
