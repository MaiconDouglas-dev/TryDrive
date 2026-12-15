#!/usr/bin/env bash
# Fixtures de DESENVOLVIMENTO para o app (Fase 3) e testes manuais da API.
# Cria um usuário de teste, uma rota com partida em Pinheiros e importa N endereços REAIS da base pública do CNEFE
# (números de imóveis; nenhum dado de destinatário). Depois de rodar, o worker geocodifica em segundo plano.
#
# Pré-requisitos: docker compose up -d postgres; CNEFE carregado (infrastructure/geocoding/README.md); backend rodando
# em http://localhost:8080 (./mvnw spring-boot:run em services/backend). Uso: scripts/dev-fixtures.sh [N=10]
set -euo pipefail
cd "$(dirname "$0")/.."
N="${1:-10}"
[[ "$N" =~ ^[0-9]+$ ]] && (( N >= 1 && N <= 200 )) || { echo "N entre 1 e 200" >&2; exit 2; }
API="${API:-http://localhost:8080/api/v1}"
EMAIL="dev+$(date +%s)@example.test"
PASS="dev-password-$(date +%s)"

curl -fsS -X POST "$API/auth/register" -H 'Content-Type: application/json' \
  -d "{\"email\":\"$EMAIL\",\"password\":\"$PASS\"}" > /dev/null
TOKEN=$(curl -fsS -X POST "$API/auth/login" -H 'Content-Type: application/json' \
  -d "{\"email\":\"$EMAIL\",\"password\":\"$PASS\",\"deviceLabel\":\"dev-fixtures\"}" \
  | python3 -c 'import sys,json; print(json.load(sys.stdin)["accessToken"])')

TEXT=$(docker compose exec -T postgres psql -U "${POSTGRES_USER:-di_app}" -d "${POSTGRES_DB:-delivery_intelligence}" -tA -c "
  SELECT string_agg(format('%s, %s, %s, São Paulo - SP, %s', initcap(btrim(s.tipo || ' ' || s.titulo || ' ' || s.nome)),
                           b.numero, initcap(b.localidade), b.cep), E'\\\\n')
  FROM (SELECT * FROM geo.cnefe_building WHERE nv_best = 1 AND cluster = 0 AND numero IS NOT NULL AND modificador = ''
        AND ST_DWithin(geom, CAST(ST_SetSRID(ST_MakePoint(-46.695, -23.565), 4326) AS geography), 2500)
        ORDER BY md5(CAST(id AS text) || 'dev-fixtures') LIMIT $N) b
  JOIN geo.cnefe_street s ON s.id = b.street_id")
[[ -n "$TEXT" ]] || { echo "base CNEFE vazia: carregue antes (infrastructure/geocoding/README.md)" >&2; exit 1; }

ROUTE=$(curl -fsS -X POST "$API/routes" -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
  -d '{"serviceDate":"2026-12-20","start":{"lat":-23.565,"lng":-46.695,"label":"Base"},"endMode":"RETURN_TO_START"}' \
  | python3 -c 'import sys,json; print(json.load(sys.stdin)["id"])')
BATCH=$(python3 -c 'import json,sys; print(json.dumps({"source":"PASTE","text":sys.argv[1].replace("\\n","\n")}))' "$TEXT" \
  | curl -fsS -X POST "$API/imports" -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' -d @- \
  | python3 -c 'import sys,json; print(json.load(sys.stdin)["id"])')

echo "usuário: $EMAIL  senha: $PASS  (conta descartável de DESENVOLVIMENTO)"
echo "rota:    $ROUTE"
echo "lote:    $BATCH  (consulte GET $API/imports/$BATCH até as linhas saírem de PENDING)"
