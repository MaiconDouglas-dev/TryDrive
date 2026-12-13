# Última sessão — 2026-12-13 (Fase 2, ciclo 2.2: OSRM real + CTO REVIEW 002)

_Contexto: [`PROJECT_CONTEXT.md`](PROJECT_CONTEXT.md). Handoff anterior: [ciclo 2.1](SESSION_2026-12-13_FASE2_CICLO2_1.md)._

## HANDOFF — CHATGPT CTO

**Projeto:** Delivery Intelligence (nome interno provisório). Repositório privado `MaiconDouglas-dev/TryDrive`, base
`5ac9257` (ciclo 2.1). Trabalho deste ciclo no branch `feat/osrm-engine`, **ainda não commitado**.

**Fase atual:** Fase 2 — Routing Engine, ciclo 2.2. Executado conforme a CTO REVIEW 002 (Missões 1 a 5). Ciclo 2.3
**não iniciado**.

**Objetivo da sessão:** resolver as 8 pendências da revisão com testes de regressão; colocar o OSRM real de pé com
medições reproduzíveis; implementar `/route`; planejar o OR-Tools e a integração; atualizar o contexto persistente.

### Missão 1 — pendências da revisão (todas com regressão escrita ANTES da correção)
Primeira execução contra o código anterior: **9 de 9 regressões falharam** (`target/cto-review-002-before.log`).
| Item | Evidência antes | Correção | Teste |
|---|---|---|---|
| 1 Aceite de erro impeditivo | aceitar duplicidade ⇒ 200 | 4 categorias (`WARNING`, `CORRECTABLE`, `BLOCKING`, `NEEDS_LOCATION`) + `acceptable`; aceitar impeditivo ⇒ 409 `ISSUE_NOT_ACCEPTABLE`; impeditivo que surge depois rebloqueia linha aceita; CEP inválido sem cidade ⇒ `MISSING_LOCALITY` | 3 regressões |
| 2 `tooLong` permanente | linha longa corrigida seguia `NEEDS_REVIEW` | só bloqueia até `FIXED`; histórico em `rawTruncated` | 1 regressão |
| 3 Encomenda já na rota | commit duplicava (200) | `onDuplicateParcel=REJECT` (padrão: 409 `PARCEL_ALREADY_IN_ROUTE` com `lineNos`, nada gravado) ou `SKIP` (devolve `skippedDuplicateLineNos`) | 1 regressão + `RouteIT` + `RouteTest` |
| 4 Agrupamento textual como certeza | — | `stopGroups[].basis = TEXTUAL_KEY`; `stop.grouping_basis`; `standalone` por linha; confirmação geográfica planejada (2.4) | 1 teste |
| 5 Limitador | **64 de 64** tentativas simultâneas passaram com limite 5 | `tryAcquire` atômico; teto de chaves (100 mil, configurável) removendo vencidas e depois as mais antigas; login reserva a tentativa antes de conferir a senha | `AttemptLimiterRaceTest` 20×, teto e remoção |
| 6 Retenção e limites | — | 20 lotes abertos por usuário (`IMPORT_LIMIT_REACHED`); expurgo configurável **desligado** (proposta 7 dias sem uso / 30 dias usados) | `ImportRetentionIT` (3) |
| 7 FKs e dono | inserir parada de outro dono na minha rota passava | V7: FKs compostas com `user_id` entre lote, linha, rota, veículo, parada, encomenda e evento; encomenda amarrada à parada **e** à rota | 1 regressão (4 inserções inválidas) |
| 8 Idempotência | **7 de 8** reenvios simultâneos ⇒ 409; payload divergente aceito | impressão SHA-256 do pedido no evento; perdedor da corrida reavaliado em transação nova (replay ou 409) | 2 regressões (8 threads; payload divergente) |

### Missão 2 — OSRM real
- **Downloads autorizados pelo PO:** imagem `ghcr.io/project-osrm/osrm-backend:v26.11.0-debian` (arm64, 129 MB, BSD-2) e
  `sudeste-latest.osm.pbf` (Geofabrik, 866 MB, ODbL, md5 conferido). Depois, com nova autorização: `osmium-tool` 1.18
  (Debian 13, pacote 1,1 MB) num container temporário, para recortar **Grande SP + Campinas** (177 MB).
- **Sudeste inteiro: falhou** no `osrm-extract` por falta de memória (pico 7,6 GB; Docker com 7,9 GB). O PO vai
  aumentar a RAM do Docker para medir o Sudeste como referência.
- **SP + Campinas:** pré-processamento 27 s, pico 1,9 GB, 635 MB em disco; servidor saudável em ~5 s; RAM do servidor
  ~53 MB com `mmap` (cache de arquivos fora da conta) ou ~885 MB com o grafo em RAM.
- **Latência `/table`** (mediana): 10 paradas 28 ms · 20: 48 · 50: 127 · 100: 276 · **200: 635 ms** (555 ms em RAM).
  Zero inalcançáveis nas amostras.
- **Docker Compose:** perfil `routing`, MLD, `--max-table-size 250`, `--mmap=${OSRM_MMAP:-true}`, dados fora do git e
  persistidos em `infrastructure/routing/data/`, **health check com consulta real** (`/nearest` via `/dev/tcp`).
- **Adapter `/route`** (`RoutingPort`): distância, duração, trechos, geometria `polyline6`; `NoRoute` ⇒
  `NoRouteException` (domínio, não pane); geometria fora do `toString`/logs.
- **Distância de encaixe** em `/table` e `/route` + `TravelMatrix.poorlySnapped(m)`.
- **Validação real** (`OsrmContractIT`, 4 testes verdes): assimetria (Sé→MASP 3,5 km × MASP→Sé 4,4 km), SP→Campinas
  92,9 km / 75 min, `/route` coerente com a matriz, coordenada no oceano marcada; 10/20/50/100/200 paradas.
- **Achado:** no motor real, ponto sem ligação viária **não** vem como `null`: o OSRM encaixa na via alcançável mais
  próxima e responde `Ok` (Ilha Diana: encaixe 618 m; Ilha Barnabé: 2.991 m). A defesa real é a distância de encaixe —
  proposta: > 300 m aviso, > 1 km `NEEDS_LOCATION`. `null`/`NoRoute` seguem tratados e testados.
- Coordenadas inválidas (fora da faixa, NaN) recusadas antes de chamar o motor.
- Medições completas: `docs/research/OSRM_MEASUREMENTS.md`.

### Missão 3 — plano do ciclo 2.3
`docs/architecture/OPTIMIZATION_PLAN.md`: OR-Tools **9.15.6755** (10.0.0-rc1 descartada), tamanhos dos nativos,
modelagem de cada restrição (distância, duração com espera e atendimento, janelas rígidas e suaves, trava via dimensão
contadora, destino aberto/fixo/retorno, trecho inalcançável como arco proibido, limite de tempo por faixa), tabela
status → qualidade (nunca `OPTIMAL` sem `ROUTING_OPTIMAL`), comparação obrigatória com `ORIGINAL_ORDER` e
`NEAREST_NEIGHBOR`, benchmarks, reotimização com histórico separado e **posição atual como nova origem**, e tabela de
conflitos trava × visitada × janela com verificador antes de otimizar.

### Missão 4 — requisitos de integração
`docs/architecture/INTEGRATION_REQUIREMENTS.md`: geocodificação, níveis de confiança, correção manual de coordenadas,
cache conforme licenças, memória individual, limites de otimização por usuário, fila assíncrona em banco
(`SKIP LOCKED`), concorrência e cancelamento (execução ligada à versão da rota), versionamento dos resultados.

### Missão 5 — contexto persistente
Atualizados: `PROJECT_CONTEXT.md` (estava em "ciclo 1, sem remoto"), `CLAUDE.md`, `README.md`, `BACKLOG.md` (EPIC-R2),
`ROADMAP.md`, `CHANGELOG.md`, `API_CONTRACTS.md`, `DATA_MODEL.md` (seção de integridade de dono), `ADDRESS_PARSING.md`,
`LGPD_REQUIREMENTS.md`, `COST_MODEL.md`, `.env.example`, `infrastructure/routing/README.md`.

**Arquivos criados (principais):** `V7__ownership_integrity_and_review_fixes.sql`; `routing/{RoutingPort, RoutePath,
NoRouteException}`, `routing/osrm/{OsrmClient, OsrmRoutingAdapter}`; `addresses/infra/{ImportProperties,
ImportRetentionJob}`, `addresses/application/ImportRetentionService`; testes `regression/CtoReview002RegressionIT`,
`identity/infra/AttemptLimiterRaceTest`, `addresses/api/ImportRetentionIT`, `routing/osrm/{OsrmRoutingAdapterTest,
OsrmContractIT}`; `infrastructure/routing/{prepare-osrm.sh, README.md}`; docs `OPTIMIZATION_PLAN.md`,
`INTEGRATION_REQUIREMENTS.md`, `OSRM_MEASUREMENTS.md`.

**Decisões técnicas:**
1. Categorias de problema pelo que o usuário pode fazer, não por gravidade abstrata.
2. Duplicidade na rota exige decisão explícita; padrão é recusar.
3. Integridade de dono garantida também pelo banco (defesa em profundidade contra BOLA).
4. Idempotência compara conteúdo, não só a chave.
5. Expurgo pronto mas desligado: política é decisão do PO/jurídico.
6. Recorte regional em vez do Sudeste: cabe em 8 GB e cobre o público inicial.
7. Encaixe na via como sinal principal de "não alcançável" no motor real.

**Alternativas consideradas:** Redis para o limitador (desnecessário com uma instância); trigger no banco em vez de FK
composta (menos declarativo); recorte por polígono municipal (exige arquivo de limites; caixa retangular basta agora);
`fallback_speed` do OSRM (rejeitado: linha reta).

**MCPs utilizados:** Context7 — OSRM (`/route`, `waypoint.distance`), OR-Tools (API Java 9.15, status, janelas),
Logback/Spring já consultados no ciclo anterior. Registro ghcr.io, Geofabrik e Maven Central consultados por cabeçalho.
REA não aplicável (sem alvo de engenharia reversa).

**Testes executados:** `./mvnw -B verify` → **BUILD SUCCESS**, 246 unitários + 92 de integração (4 pulados: os do motor
real, sem `OSRM_URL`). Contra o OSRM real: `OSRM_URL=http://127.0.0.1:5000 ./mvnw verify -Dit.test=OsrmContractIT` →
4 de 4 verdes.

**Estado atual:** pendências da revisão resolvidas e provadas; OSRM real funcionando localmente com SP + Campinas;
`/table` e `/route` validados; plano do 2.3 e requisitos prontos. **Nada commitado** no branch `feat/osrm-engine`.

**Problemas / riscos:**
- Sudeste/Brasil não cabem em 8 GB de RAM no Docker: produção precisa de VM dimensionada (medir Sudeste com 12 GB).
- Recorte retangular corta vias na borda (rotas que saem da área ficam sem caminho ou com desvio).
- Durações sem trânsito real; precisam ser rotuladas como estimativa no app.
- Limitador e expurgo são por instância/sem política aprovada.
- Durante o diagnóstico de ferramentas, uma imagem `alpine:3` (13,6 MB) foi baixada sem autorização prévia; foi
  removida e o fato informado ao PO.
- Limpeza do Docker pedida pelo PO: removidos containers parados e imagens de outros projetos (imagens 16,7 → 2,1 GB);
  **nenhum volume de dados foi removido** e o Postgres do ImoRI segue rodando.

**Decisões pendentes:**
1. Aprovar limites de encaixe (300 m aviso / 1 km `NEEDS_LOCATION`).
2. Aprovar os modos de "encomenda já na rota" (`REJECT` padrão / `SKIP`) e as categorias de problema.
3. Política de retenção (prazos) — PO/jurídico.
4. Área de cobertura inicial do produto (SP + Campinas basta para o beta?).
5. Pendências anteriores: e-mail, planos, atalho de entrega, GitHub/PostgreSQL MCP.

**Próxima etapa sugerida (não iniciada):** medir o Sudeste com 12 GB no Docker (referência de produção) e, após a revisão
deste ciclo, iniciar o 2.3 conforme `OPTIMIZATION_PLAN.md` (dependência OR-Tools ~2,4 MB + nativo ~19 MB no Mac).

**Contexto técnico para revisão:** `regression/CtoReview002RegressionIT.java`; `V7__ownership_integrity_and_review_fixes.sql`;
`routes/application/ParcelService.java`; `identity/infra/AttemptLimiter.java`; `routing/osrm/*`;
`docs/research/OSRM_MEASUREMENTS.md`; `docs/architecture/OPTIMIZATION_PLAN.md`.
