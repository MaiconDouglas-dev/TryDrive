#!/usr/bin/env bash
# Pré-processa um extrato OSM para o OSRM (algoritmo MLD) e mede tempo, pico de RAM e disco de cada etapa.
# Uso: infrastructure/routing/prepare-osrm.sh sudeste-latest.osm.pbf
# Requer: Docker; o .osm.pbf em infrastructure/routing/data/ (ignorado pelo git; dados © OpenStreetMap, ODbL).
set -euo pipefail

IMAGE="${OSRM_IMAGE:-ghcr.io/project-osrm/osrm-backend:v26.11.0-debian}"
PBF="${1:?informe o arquivo .osm.pbf em infrastructure/routing/data/}"
DATA_DIR="$(cd "$(dirname "$0")/data" && pwd)"
BASE="${PBF%.osm.pbf}"

[[ -f "$DATA_DIR/$PBF" ]] || { echo "Não encontrado: $DATA_DIR/$PBF" >&2; exit 1; }

run_step() {
	local name="$1"; shift
	local started ended
	started=$(date +%s)
	# memory.peak (cgroup v2) do próprio container = pico de RAM da etapa.
	local peak status=0
	peak=$(docker run --rm -v "$DATA_DIR:/data" --entrypoint sh "$IMAGE" -c \
		"$* >/data/${BASE}.${name}.log 2>&1; status=\$?; cat /sys/fs/cgroup/memory.peak 2>/dev/null || echo 0; exit \$status") \
		|| status=$?
	ended=$(date +%s)
	printf "%-10s %6ss  pico RAM %6s MB  status %s\n" "$name" "$((ended - started))" "$(( ${peak:-0} / 1024 / 1024 ))" "$status"
	if [[ $status -ne 0 ]]; then
		[[ $status -eq 137 ]] && echo "  -> morto por falta de memória (OOM). Aumente a RAM do Docker ou recorte a área." >&2
		tail -5 "$DATA_DIR/${BASE}.${name}.log" >&2 || true
		exit "$status"
	fi
}

echo "RAM total do Docker: $(( $(docker info --format '{{.MemTotal}}') / 1024 / 1024 )) MB · CPUs: $(docker info --format '{{.NCPU}}')"
echo "Disco livre: $(df -h "$DATA_DIR" | tail -1 | awk '{print $4}')"

echo "Imagem: $IMAGE"
echo "Extrato: $PBF ($(du -h "$DATA_DIR/$PBF" | cut -f1))"
run_step extract  "osrm-extract -p /opt/car.lua /data/$PBF"
run_step partition "osrm-partition /data/${BASE}.osrm"
run_step customize "osrm-customize /data/${BASE}.osrm"
echo "Disco dos arquivos .osrm*: $(du -ch "$DATA_DIR/${BASE}".osrm* | tail -1 | cut -f1)"
