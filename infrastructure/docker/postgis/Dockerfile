# PostgreSQL 18 + PostGIS 3 sobre a imagem oficial (multi-arch: amd64 e arm64).
# A imagem postgis/postgis publica apenas amd64; no Apple Silicon ela roda emulada.
FROM postgres:18-bookworm

RUN apt-get update \
 && apt-get install -y --no-install-recommends postgresql-18-postgis-3 \
 && rm -rf /var/lib/apt/lists/*
