# Última sessão — 2026-12-15 (Fase 2, ciclo 2.5: CTO REVIEW 005 — integração completa do motor logístico)

_Contexto: [`PROJECT_CONTEXT.md`](PROJECT_CONTEXT.md) · Revisão da fase: [`PHASE2_REVIEW.md`](PHASE2_REVIEW.md) ·
Handoff anterior: [CTO REVIEW 004 + ciclo 2.4](SESSION_2026-12-15_CTO_REVIEW_004_CICLO_2_4.md)._

## HANDOFF — CHATGPT CTO

**Projeto:** Delivery Intelligence (nome interno provisório) · repositório privado `MaiconDouglas-dev/TryDrive`.

**Fase atual:** Fase 2 — Routing Engine, ciclo 2.5 (subciclos 2.5.1 a 2.5.6). **Fase 3 não iniciada.**

**Estado do Git:** branch `feat/cycle-2-5`, base `891e5f9` (último commit remoto). **Commits locais, sem push** —
aguardam aprovação do PO:
| Commit | Subciclo |
|---|---|
| `5d4892f` | 2.5.1 — aprimoramento do geocodificador |
| `e75ba1f` | 2.5.2–2.5.3 — geocodificação na importação, memória e agrupamentos |
| `9f542cb` | 2.5.4–2.5.5 — API assíncrona, reotimização e versões (commit único: código acoplado) |
| (este) | 2.5.6 — ponta a ponta, OpenAPI, plano mobile, documentação |

Cada commit de código foi testado **isoladamente** (o restante guardado em `git stash`) com `./mvnw verify` completo.

**Objetivo da sessão:** cumprir a CTO REVIEW 005 em subciclos, testando e commitando cada um, e preparar o encerramento
da Fase 2.

### Implementação realizada
**2.5.1 Geocodificador (Missão 1)**
- V9 + carga: pontos de cada número agrupados por proximidade (DBSCAN 40 m em SIRGAS 2000/UTM 23S) **antes** do
  centroide; 94.841 números (3,7%) tinham pontos em lugares distintos e agora viram candidatos distintos.
- Consulta com UF (fora ⇒ `OUT_OF_COVERAGE`), bairro (desempata homônimos, mas pede confirmação) e complemento
  (KM). Números: `150A` (base 150 + motivo), `KM 12`, quadra/lote, `SN`.
- `MATCHED` só com precisão de imóvel, número exato, confiança ≥ limiar e nenhum sinal de risco (CEP divergente
  conhecido, coordenada estimada, pontos dispersos, número não encontrado, sufixo, homônimos…). CEP desconhecido na base
  = provável digitação: não bloqueia.
- CEP antes do LIMIT; ordem determinística; `NOT_LOADED` × `UNAVAILABLE` × `NOT_FOUND` × `OUT_OF_COVERAGE`;
  proveniência (`IBGE_CNEFE_2022`, municípios + hash dos arquivos, data); limiares/pesos em `di.geocoding.*` (0,70
  experimental); erro de banco sem a mensagem original (pode conter endereço).

**2.5.2 Importação (Missão 2)** — V10; estado por linha (`PENDING`, `PROCESSING`, `LOCATED`, `NEEDS_REVIEW`,
`AMBIGUOUS`, `NOT_FOUND`, `OUT_OF_COVERAGE`, `MANUAL`, `IGNORED`); worker em lotes com `FOR UPDATE SKIP LOCKED`,
recuperação de linha presa, espera antes de nova tentativa; candidatos persistidos com FK de dono; corrigir o endereço
apaga candidatos e ponto (chave `geo_input_key`); resposta com `geo`, `geoStats`, `blockers`.

**2.5.3 Memória e agrupamentos (Missões 3–4)** — `PUT /imports/{id}/lines/{n}/location`: candidato ou pino (+ entrada),
validado por cobertura (≤ 2 km da base carregada) e encaixe na via (OSRM `/nearest`: 50 m aviso, 150 m recusa —
configuráveis); dono verificado ANTES (alheio = 404). Memória privada reaproveitada no mesmo usuário, `GET/DELETE
/address-memory`. Grupos: texto sugere; `GEO_CONFIRMED` só com imóvel + confiança + mesma entrada + ≤ 30 m; senão
`NEEDS_CONFIRMATION` (confirmar ou separar). Junção com parada existente só com geografia compatível. Commit exige
localização (`di.imports.location.required`, padrão `true`).

**2.5.4 API assíncrona (Missões 5–6, 9)** — V11; `POST/GET/DELETE /routes/{id}/optimizations` e `…/apply`; 202 +
`Location`; estados QUEUED/RUNNING/SUCCEEDED/FAILED/CANCELLED/STALE. Worker: reivindicação atômica sob advisory lock
(teto global no banco), limitador por instância, batimento, recuperação de worker caído, tentativas, expiração; nenhuma
transação aberta durante OSRM/OR-Tools; cancelamento conferido entre fases. Limites: 1 ativa por rota (índice único) e
por usuário, diárias por plano (`optimization.daily_runs`), teto da fila (503), trava por usuário entre instâncias,
`Idempotency-Key` com impressão do pedido. Explicação estruturada sem IA (economia física × pontuação, movimentos,
restrições, locais a revisar, rótulos "sem trânsito").

**2.5.5 Reotimização e versões (Missões 7–8)** — `REOPTIMIZE` com posição atual, histórico real (ordem dos eventos),
destino original; aprovação de flexibilização por **parada + restrição + revisão da rota**; `route.revision` mantida por
triggers (paradas, encomendas, eventos, versões) — a versão JPA não protegia os filhos; aplicação atômica (linha da rota
travada) cria versão imutável com métricas, explicação, baselines, geometria e id da execução; obsoleto/cancelado/
falho/inviável nunca aplicado.

**2.5.6 Encerramento (Missões 10–12)** — benchmark ponta a ponta real; amostra independente nova de geocodificação;
`openapi.json` gerado do código; `scripts/dev-fixtures.sh` (executado com sucesso); plano mobile; documentação.

### Testes executados
| Comando | Resultado |
|---|---|
| `./mvnw -B verify` (final, build limpo) | **BUILD SUCCESS — 283 unitários + 144 de integração, 0 falhas**; 4 pulados (OSRM real) |
| `OSRM_URL=… ./mvnw verify -Dit.test=OsrmContractIT` | **4/4** contra o OSRM real |
| Isolados por commit | 2.5.1: 283 + 117 ✅ · 2.5.2–2.5.3: 283 + 129 ✅ · 2.5.4–2.5.5: 283 + 143 ✅ |
| `EndToEndBenchmark -De2e=true` | fluxo completo 10/20/50/100/200 ✅ |
| `OsmReferenceBenchmark` (amostra comercial nova) | 12.648 locais ✅ |
| `scripts/dev-fixtures.sh 10` | ✅ (worker agendado localizou 10/10) |

Testes novos: `CnefeGeocoderIT` (25), `ImportGeocodingIT` (12), `OptimizationIT` (14), `OpenApiExportIT` (1), varredura
de segurança com 7 endpoints novos (34 no inventário). Cenários de robustez cobertos: ambíguos, incorretos, encomendas
repetidas, agrupamento indevido, travas, janelas obrigatórias, entregas concluídas, correção manual, fora da cobertura,
falha do OSRM, cancelamento durante a execução, rota alterada durante o processamento, worker reiniciado, pedidos e
workers simultâneos, acesso de outros usuários.

### Resultados (detalhes em `docs/research/END_TO_END_BENCHMARK.md`)
| Endereços | Revisão manual | Ignoradas | Paradas | Encomendas preservadas | Geocodificar | Matriz OSRM | OR-Tools | Ponta a ponta |
|---|---|---|---|---|---|---|---|---|
| 10 | 0 | 1 | 10 | 11/11 | 0,35 s | 0,06 s | 5,3 s* | 8,3 s |
| 50 | 4 | 1 | 50 | 51/51 | 0,9 s | 0,1 s | 5,0 s | 11,6 s |
| 100 | 7 | 2 | 99 | 100/100 | 1,5 s | 0,2 s | 10,0 s | 22,6 s |
| 200 | 11 | 3 | 198 | 199/199 | 3,1 s | 0,6 s | 20,0 s | 45,2 s |

\* inclui a carga da biblioteca nativa. Todas `FEASIBLE_APPROXIMATE`; reotimização após 30% concluído aplicada em todos
os tamanhos. Economia contra a ordem da lista (sorteada, referência fraca) não é economia de campo.
Amostra independente nova (comercial): 99% encontrados, discordância mediana 17 m, 1,9% dos `MATCHED` a > 150 m,
**42% em revisão**.

### Decisões técnicas
- Orquestração da geocodificação no módulo `geocoding` (estado em `addresses` via API pública `ImportGeocoding`) para
  evitar ciclo de módulos; `AddressText` exposto como interface nomeada.
- Revisão da rota por **triggers** (não versão JPA).
- Fila em PostgreSQL, sem broker; advisory locks para limites entre instâncias.
- Bairro sozinho desempata homônimos mas pede confirmação; CEP desconhecido não bloqueia.
- Janelas das paradas tratadas como obrigatórias neste ciclo.
- Testes legados com `di.imports.location.required=false` (`src/test/resources/config/application.yml`); fluxo geográfico
  testado com `true`. Motor viário **dublê** no CI (`FakeRoutingConfiguration`); OSRM real só no benchmark.

### Problemas encontrados e corrigidos nesta sessão
- Docker Desktop parado/caindo no início (reiniciado; sem perda).
- Migração antiga no `target/` após dividir V10/V11 (build limpo resolveu).
- `@EntityGraph` FETCH tornava candidatos lazy fora da transação (500): grafo `LOAD` + subselect.
- Texto de SQL perdeu espaço (`RETURNINGid`) por causa do text block.
- Pino manual validava cobertura antes do dono (422 para linha alheia): dono primeiro (404).

### Riscos e limitações
Licença comercial do CNEFE (bloqueia produção) · cobertura só São Paulo + Campinas · 42% de revisão em endereços
comerciais · OR-Tools não interrompível no meio · sem trânsito real · moto como carro · janelas sem distinção de
preferência na parada · detecção dos limites de encaixe não medida · ponta a ponta numa área (Pinheiros) e com revisão
humana simulada.

### Decisões pendentes (PO / CTO)
1. **Aprovar o push** dos 4 commits (`feat/cycle-2-5`) para o GitHub e o merge na `main`.
2. **Aprovar o encerramento da Fase 2** (revisão em `PHASE2_REVIEW.md`).
3. Licença comercial do CNEFE; provedores externos de geocodificação (contas); tiles de mapa; e-mail; planos;
   retenção (LGPD).

### Próxima etapa sugerida (sem avançar)
Fase 3 — ciclo 3.1 (scaffold Flutter, auth, cliente gerado do `openapi.json`), conforme
`docs/architecture/MOBILE_IMPLEMENTATION_PLAN.md`, depois das aprovações acima.

### Contexto técnico para revisão
- Geocodificação: `geocoding/infra/CnefeGeocoder.java`, `geocoding/application/{ImportGeocodingWorker,LocationService}.java`,
  `addresses/ImportGeocoding.java`, `addresses/domain/{ImportLine,ImportBatch}.java`.
- Otimização: `routes/planning/*` (store, snapshot, worker, service, apply, proposta).
- Migrações: `V9__geo_building_clusters.sql`, `V10__geo_resolution.sql`, `V11__optimization_queue_and_route_versions.sql`.
- Contratos: `docs/api/API_CONTRACTS.md`, `docs/api/openapi.json`.
- Nenhum dado pessoal de destinatário, nenhuma despesa, nenhum deploy, nenhum push.
