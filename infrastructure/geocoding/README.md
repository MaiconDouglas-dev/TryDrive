# Base de geocodificação — CNEFE 2022 (IBGE)

Base própria de geocodificação (ciclo 2.4). Os dados ficam **fora do Git** em `infrastructure/geocoding/data/`.

## Fonte, licença e atribuição
- **Fonte:** IBGE, Censo Demográfico 2022, Cadastro Nacional de Endereços para Fins Estatísticos (CNEFE), arquivos
  municipais em `https://ftp.ibge.gov.br/Cadastro_Nacional_de_Enderecos_para_Fins_Estatisticos/Censo_Demografico_2022/Arquivos_CNEFE/CSV/Municipio/35_SP/`.
- **Licença de reutilização comercial: NÃO CONFIRMADA** (ver `docs/research/GEOCODING_RESEARCH.md` §6.5). Uso atual:
  desenvolvimento e benchmark. Produção depende de confirmação com o IBGE ou parecer jurídico.
- Atribuição: "Fonte: IBGE, Censo Demográfico 2022 — CNEFE".
- Sem dados de moradores (sigilo estatístico); há nomes de estabelecimentos.

## Arquivos baixados (2026-12-15, autorizados pelo PO)
| Arquivo | Compactado | CSV | Registros | SHA-256 |
|---|---|---|---|---|
| `3550308_SAO_PAULO.zip` | 177 MB | 945 MB | 5.689.391 | `6071947b633a096e093c7a04399ba6b24f8bcfef41b8d034c462cd70dc6fecc3` |
| `3509502_CAMPINAS.zip` | 14 MB | 100 MB | 574.086 | `e8e14c62dcc6cfc1c068d2f17c86c852646bb5eaca0b1a191c705f9ac352db7e` |

Baixar de novo:
```bash
B=https://ftp.ibge.gov.br/Cadastro_Nacional_de_Enderecos_para_Fins_Estatisticos/Censo_Demografico_2022/Arquivos_CNEFE/CSV/Municipio/35_SP
mkdir -p infrastructure/geocoding/data && cd infrastructure/geocoding/data
curl -fsSLO --proto '=https' "$B/3550308_SAO_PAULO.zip" && curl -fsSLO --proto '=https' "$B/3509502_CAMPINAS.zip"
shasum -a 256 *.zip   # compare com a tabela acima
```

## Carregar no Postgres de desenvolvimento
```bash
docker compose up -d postgres        # e aplique as migrações (suba o backend uma vez: V8 cria o schema geo)
infrastructure/geocoding/load-cnefe.sh infrastructure/geocoding/data/3509502_CAMPINAS.zip infrastructure/geocoding/data/3550308_SAO_PAULO.zip
```
Recarregar um município substitui os dados dele. Medido no Mac M5 (Docker 8 GB), com os grupos espaciais da V9:
**103 s** no total, pico de **441 MB** de RAM no Postgres, **756 MB** em disco após `VACUUM FULL` (60.535 logradouros,
2,77 milhões de pontos). (Sem grupos, ciclo 2.4: 70 s, 415 MB, 710 MB.)

## Referência independente (OpenStreetMap)
Para o benchmark, locais públicos com endereço foram extraídos do mapa local do OSRM (`sp-campinas.osm.pbf`, © colaboradores
do OpenStreetMap, ODbL) com `osmium` num contêiner temporário: `public-places.tsv` (calibração, 2.4) e
`commerce-places.tsv` (avaliação independente nova, 2.5.6), ambos em `data/osm/` (fora do Git).
