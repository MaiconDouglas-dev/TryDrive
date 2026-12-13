# Motor de rotas (OSRM self-hosted)

ADR-0003. OSRM v26.11.0 (BSD-2), perfil `car`, algoritmo MLD, sobre extrato regional do OpenStreetMap.

**Atribuição obrigatória (ODbL):** "Dados de mapa © colaboradores do OpenStreetMap" — deve aparecer no app e em
qualquer material que mostre rotas ou mapas. Fonte do extrato: Geofabrik (download.geofabrik.de).

## Preparar (uma vez por atualização do mapa)
```bash
cd infrastructure/routing/data
curl -fLO https://download.geofabrik.de/south-america/brazil/sudeste-latest.osm.pbf
curl -fLO https://download.geofabrik.de/south-america/brazil/sudeste-latest.osm.pbf.md5
md5 -q sudeste-latest.osm.pbf   # comparar com o .md5
# Recorte Grande SP + Campinas (cabe em 8 GB de RAM no Docker; o Sudeste inteiro não cabe)
docker run --rm -v "$PWD:/data" --entrypoint bash ghcr.io/project-osrm/osrm-backend:v26.11.0-debian -c \
  'apt-get update -qq && apt-get install -y -qq --no-install-recommends osmium-tool && \
   osmium extract -b -47.25,-24.05,-46.15,-22.75 --overwrite -o /data/sp-campinas.osm.pbf /data/sudeste-latest.osm.pbf'
cd ../../..
infrastructure/routing/prepare-osrm.sh sp-campinas.osm.pbf
```
Os arquivos (`*.osm.pbf`, `*.osrm*`) ficam em `infrastructure/routing/data/`, ignorados pelo git.

## Subir e testar
```bash
docker compose --profile routing up -d osrm        # OSRM_DATASET=sp-campinas (padrão), OSRM_MMAP=true
curl 'http://127.0.0.1:5000/table/v1/driving/-46.633309,-23.550520;-46.655881,-23.561414?annotations=duration,distance'
cd services/backend && OSRM_URL=http://127.0.0.1:5000 ./mvnw verify -Dit.test=OsrmContractIT
```

## Medições
Resumo (detalhes em `docs/research/OSRM_MEASUREMENTS.md`): SP + Campinas prepara em 27 s com pico de 1,9 GB e 635 MB
em disco; servidor sobe em ~5 s; matriz de 200 paradas em ~0,6 s. O Sudeste inteiro estourou 7,9 GB de RAM no
pré-processamento.
