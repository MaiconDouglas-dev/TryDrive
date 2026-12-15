# Última sessão — 2026-12-15 (Fase 2: correções da CTO REVIEW 004 + ciclo 2.4, geocodificação CNEFE)

_Contexto: [`PROJECT_CONTEXT.md`](PROJECT_CONTEXT.md). Handoff anterior: [ciclo 2.3](SESSION_2026-12-15_FASE2_CICLO2_3.md)._

## HANDOFF — CHATGPT CTO

**Projeto:** Delivery Intelligence (nome interno provisório). Repositório privado `MaiconDouglas-dev/TryDrive`, base
`cb41cac` (ciclo 2.3). Trabalho no branch `fix/cto-review-004`, **ainda não commitado**.

**Fase atual:** Fase 2 — Routing Engine. Correções do ciclo 2.3 (Missões 1–4) e preparação do ciclo 2.4 (Missões 5–6).
Depois da autorização do PO ("Autorizo SP + Campinas"), o **ciclo 2.4** foi executado: CNEFE de São Paulo + Campinas
baixado, carregado e medido; `CnefeGeocoder` implementado e avaliado (seção "Ciclo 2.4" abaixo). Ciclo 2.5 não iniciado.

**Objetivo da sessão:** corrigir o modelo do OR-Tools e a reotimização, investigar memória nativa e robustez, endurecer
o workflow do OSRM, avaliar a viabilidade do CNEFE antes de qualquer download, especificar a inteligência geográfica.

### Missão 1 — modelo matemático (regressão escrita ANTES da correção)
- **Achado confirmado:** DURATION usava custo de arco (deslocamento + atendimento) **e** custo de span (deslocamento +
  atendimento + espera): contava deslocamento e atendimento duas vezes e espera uma.
- **Evidência antes:** `OrToolsObjectiveRegressionTest` falhou 2 de 5 (`target/cto-review-004-before-objective.txt`):
  na instância feita à mão, o OR-Tools escolheu A→B (deslocamento 200 s + espera 150 s = 350 s) em vez de B→A
  (deslocamento 300 s, sem espera = 300 s); contra força bruta, 5584 × 5457.
- **Correção:** custo da folga (espera) = 1 em vez de span. Objetivo do OR-Tools = exatamente a pontuação do
  `RouteOptimizer`: DURATION = deslocamento + atendimento + espera + atraso em preferências × penalidade; DISTANCE =
  distância + atraso × penalidade. 5/5 passam, incluindo força bruta nos 3 modos de fim com janelas, espera e
  preferências.
- **Benchmarks afetados repetidos:** todas as 40 linhas DURATION (sintético + OSRM, 10–200 paradas, 3 repetições),
  com ganhos **separados** em Δ distância, Δ duração e Δ pontuação.

### Missão 2 — reotimização (defeitos provados contra o código antigo)
- **Antes:** com retorno, o problema futuro terminava na posição atual (a matriz com o depósito era recusada:
  "esperado 2"); janela obrigatória vencida virava preferência sozinha (`target/cto-review-004-before-reoptimization.txt`).
- **Agora (`FutureRoute`):** `EndPoint.ORIGINAL_START` vira destino fixo no problema futuro; matriz pedida na ordem
  [posição atual, futuras, fim]; histórico real na ordem em que as entregas aconteceram (validado contra as
  concluídas); travas reindexadas pelas posições já ocupadas pelo histórico real.
- **Nada obrigatório é relaxado sozinho:** janela obrigatória vencida, trava em posição já ocupada ou fora da rota
  futura ⇒ `ConstraintConflict.requiresDecision = true`; `problem()` lança `IllegalStateException` até o usuário
  aprovar explicitamente (`approvedRelaxations`). Preferência vencida só informa.
- **Testes (11):** retorno ao depósito original, destino fixo, aberto, nenhuma parada restante (só o trecho até o
  depósito), uma restante, concluídas fora da ordem, histórico inconsistente, janela obrigatória vencida (bloqueia e,
  com decisão, libera), preferência vencida, travas impossíveis, conflitos que dependem da matriz.

### Missão 3 — recursos nativos e robustez
- **Ciclo de vida (conferido no bytecode do jar 9.15.6755):** `RoutingModel` e `RoutingIndexManager` são donos da
  memória C++ e só a liberam em `delete()` ou no `finalize()`. A `Assignment` pertence ao modelo.
- **Evidência:** 300 resoluções consecutivas sem `delete()`: RSS 174 → 763 MB, 750 MB depois de GC + finalização. Com
  `delete()` em `finally`: 155–175 MB estável. Não chamo de vazamento estrito (os objetos eram finalizáveis), mas
  dependia de um GC que quase não roda.
- **Simultâneas (100 paradas, 2 s):** 1/2/4/8 em paralelo, todas resolvidas, tempo de parede ≈ 2 s, CPU ≈ 2 s × n,
  RSS de pico 166–201 MB.
- **Timeout:** respeitado (teste com 80 paradas e 500 ms).
- **Bug novo achado:** janela que começa depois do horizonte (48 h) lançava `Solver$FailException` na montagem (viraria
  erro 500). Agora vira `ROUTING_INFEASIBLE`; o solver segue utilizável (teste de 20 falhas alternadas).
- **Limite de concorrência preparado:** `OptimizationConcurrencyLimiter` (1 por usuário, teto = núcleos − 1, sem fila),
  com teste de contenção (16 threads, nunca passou do teto, nenhuma vaga perdida).
- **Instâncias com solução viável conhecida (`JANELAS_VIAVEIS`):** rota-certificado montada antes das janelas
  (vizinho mais próximo + inversões); 30% das paradas com janela obrigatória em volta da chegada no certificado.
- **Achado importante:** com limite rígido, o solver **não achava** a rota viável que existia (PATH_CHEAPEST_ARC já
  falhava com 20 paradas; nenhuma estratégia rígida achou com 100 ou 200). Penalidade de 100.000/s **só na busca**
  achou em todos os tamanhos. O validador continua rejeitando qualquer atraso em janela obrigatória. Adotado como padrão.

### Missão 4 — workflow `osrm-real`
- Entradas só chegam ao shell por variáveis de ambiente (nenhuma interpolação `${{ inputs }}` em `run:`).
- Validação: extrato só `[a-z0-9-/]`, sem `..`, terminando em `-latest.osm.pbf`; recorte com 4 números, limites
  geográficos e mínimo < máximo. Testada localmente: aceita a entrada padrão; recusa `../`, `; rm -rf /`, `$(id)` e
  recorte invertido.
- Download só HTTPS (`--proto '=https'`) + checagem MD5; `set -euo pipefail`; health check no centro do recorte que
  **falha** o job (com logs do OSRM) se não responder em 120 s.
- **Não executado** (consome minutos do Actions).

### Missão 5 — CNEFE (viabilidade, antes do download)
Detalhes em `docs/research/GEOCODING_RESEARCH.md` §6.
- **Fonte oficial:** FTP público do IBGE. Produto útil = **CNEFE completo** (`Arquivos_CNEFE`, 2024-05-20), com texto do
  endereço + coordenada + nível de geocodificação; não o "Coordenadas dos endereços" (sem texto).
- **Versão:** Censo 2022, publicação de 2024; não há mais nova.
- **Tamanhos (compactados):** São Paulo (capital) 177 MB; Campinas 14 MB; estado de SP 1,0 GB. Descompactado: não
  informado (estimativa 5–8×, a medir).
- **Níveis (`NV_GEO_COORD`):** 1 original, 2 modificada (apartamentos), 3 estimada — imóvel; 4 face de quadra, 5
  localidade, 6 setor — **não** são imóvel e nunca serão tratados como precisos. A nota **não informa erro em metros**.
- **Privacidade:** sem dados de moradores (sigilo estatístico); há nome de estabelecimentos.
- **Licença:** **não encontrada** na nota nem no FTP ("arquivos públicos"). A nota cita rotas e logística como usos
  potenciais, mas isso não é licença. Busca indicou CC BY-ND 3.0 em páginas do governo (não verificado para o CNEFE);
  "sem derivações" exigiria análise jurídica para um índice derivado. **Bloqueio para produção, não para dev.**
- **Plano:** schema `geo` separado dos dados pessoais; `geo.cnefe_address` e `geo.cnefe_street`; índices btree
  (exato), `pg_trgm` GIN (aproximado, em ruas distintas), GiST (espacial); `unaccent` na consulta. Estimativas a medir:
  6–7 milhões de linhas e 2–4 GB com índices para SP + Campinas; carga com o OSRM parado (Docker de 8 GB).
- **Arquitetura:** `GeocodingPort` (módulo `geocoding`) devolvendo lista de candidatos com precisão e confiança;
  `CnefeGeocoder` local; provedor externo atrás da mesma porta só se autorizado.
- **Benchmark planejado:** dev × avaliação separados; ruído sintético só para normalização; referência independente com
  locais públicos verificáveis; ≥ 2 provedores externos recebendo só endereços públicos.

### Missão 6 — inteligência geográfica (especificação, nada implementado)
`docs/research/GEOCODING_RESEARCH.md` §7: pino manual (`MANUAL`, com auditoria), memória individual por usuário,
detecção de imprecisão (nível + encaixe + confiança + ambiguidade), fora da cobertura (`OUT_OF_COVERAGE`), e
agrupamento: **proximidade sozinha não junta encomendas** — exige logradouro, número, complemento/entrada compatíveis e
precisão de imóvel; o resto vira sugestão. 50/150 m seguem como hipótese a calibrar.

### Ciclo 2.4 — geocodificação CNEFE (após autorização)
**Download:** `3550308_SAO_PAULO.zip` (177 MB) e `3509502_CAMPINAS.zip` (14 MB) do FTP oficial do IBGE, HTTPS, integridade
conferida (`unzip -t`), SHA-256 registrado em `infrastructure/geocoding/README.md`; fora do Git.

**Carga medida** (`infrastructure/geocoding/load-cnefe.sh`, migração V8 = schema `geo` separado, sem FK para dados de
usuários): 6.263.477 registros em **70 s**, pico de **415 MB** de RAM no Postgres, **710 MB** em disco com índices →
60.535 logradouros e 2.582.367 números (99% no nível 1 do IBGE). A estimativa anterior (2–4 GB) estava alta.

**`CnefeGeocoder`** (módulo `geocoding`, `GeocodingPort`): trigramas sobre o nome do logradouro, número exato ou vizinho
(marcado `STREET_SEGMENT`), precisão vinda do nível do IBGE, confiança com motivos (`CEP_MISMATCH`, `FAR_FROM_CEP_AREA`,
`STREET_TYPE_MISMATCH`, `HOMONYM_STREETS`, `NUMBER_NOT_FOUND`…). Status `MATCHED`, `NEEDS_REVIEW` (novo), `AMBIGUOUS`,
`NOT_FOUND`, `OUT_OF_COVERAGE`. `AddressText` do módulo `addresses` exposto como interface nomeada `text` (mesma chave
dos dois lados). 16 testes de integração com ruas fictícias.

**Resultados (metades de avaliação; detalhes em `GEOCODING_RESEARCH.md` §8):**
| Benchmark | Resultado |
|---|---|
| CNEFE + ruído, endereço limpo ou abreviado | 99,8% logradouro e número certos; 99,6% `MATCHED`; 0% falso positivo |
| Sem CEP / sem tipo e título | 98,7% / 98,3% certos; 88% / 85% `MATCHED`, resto revisão; ≤ 0,3% falso positivo |
| Erro de digitação | 93,3% certos; 51% `MATCHED`, 37% revisão; 0,2% falso positivo |
| 2.516 locais públicos do OSM (independente) | 97,8% encontrados; 73% `MATCHED`, 22% revisão; imóvel: discordância mediana 37 m, p95 ~205 m; **5,3% dos `MATCHED` a > 150 m** |
| Encaixe na via, 3.000 pontos de imóvel verificados | mediana 3,8 m, p99 45 m; falso alarme 0,7% (> 50 m) e 0,1% (> 150 m) |
| Latência | ~7 ms mediana, ~13 ms p95 por endereço (Postgres local) |

**Achados durante a medição (corrigidos):**
- Busca de logradouro varria o município inteiro (46 ms em Campinas): índice de trigramas forçado, 4,5 ms.
- A 1ª medição de latência (120 ms) era o benchmark abrindo uma conexão por consulta; corrigido no benchmark.
- Logradouro só parecido saía `MATCHED` com confiança 0,3 e ponto a 25 km ⇒ status `NEEDS_REVIEW` abaixo de 0,70.
- Homônimos e tipo diferente ("Travessa 8" × "VIELA 8", 19 km) ⇒ sinais que sempre pedem revisão.
- O primeiro teste de "CEP de outra área" usava o centro do CEP e punia avenidas longas ⇒ passou a usar o endereço mais
  próximo do CEP.

**Calibração e honestidade:** limiar 0,70 escolhido pela varredura nas metades de desenvolvimento. As três regras de
sinal de risco vieram da análise dos casos distantes da referência OSM **inteira**, então a metade de avaliação do OSM
está parcialmente contaminada para elas. A amostra CNEFE de avaliação não influenciou nada.

**Não feito:** provedores externos (exigem conta/chave e possível custo — autorização), API de geocodificação, ligação
com a importação/paradas, medição da DETECÇÃO de pontos errados pelos limites de encaixe, área rural (não há na base).
`osmium-tool` foi reinstalado num contêiner temporário (repositório oficial do Debian, mesmo pacote já autorizado para o
recorte do mapa) para extrair os locais públicos do OSM local.

### Resultados do benchmark repetido (DURATION, 40 linhas; `docs/research/OPTIMIZATION_BENCHMARK.md`)
- **OR-Tools escolhido e viável em 40/40.** Nenhuma `OPTIMAL`.
- **Correção de conclusão do 2.3:** janelas conflitantes com 100/200 paradas **não eram impossíveis** — agora sem
  violação obrigatória em todas. O relatório anterior culpou o gerador; era o modelo.
- **JANELAS_VIAVEIS:** viável em 10/10, sempre ≤ certificado.
- **Sem janelas, ganho físico sobre o vizinho mais próximo:** duração 1,1–17,7%, distância 0,7–27,6%.
- **Com preferências, pode haver aumento físico:** JANELAS_CONFLITANTES OSRM 20 paradas: +23,9% distância e +16,4%
  duração contra o vizinho, com −83,9% de pontuação (troca km por pontualidade). Agora isso aparece separado.
- Rodada levou ~23 min (a de 2026-12-13, ~5 h; causa não determinada).

### Arquivos criados
`OptimizationConcurrencyLimiter`; testes `OrToolsObjectiveRegressionTest`, `KnownFeasibleWindowsTest`,
`OptimizationConcurrencyLimiterTest`; sob demanda `OrToolsStressProbe`, `FirstSolutionExperiment`.
Ciclo 2.4: módulo `geocoding` (`GeocodingPort`, `GeocodingQuery`, `GeocodingResult`, `GeocodeCandidate`, `Precision`,
`infra/CnefeGeocoder`), `V8__geo_cnefe.sql`, `infrastructure/geocoding/{README.md,load-cnefe.sh,osm_reference.py}`,
testes `CnefeGeocoderIT` (16), sob demanda `GeocodingBenchmark` e `OsmReferenceBenchmark`.

### Arquivos modificados
`OrToolsSolver`, `FutureRoute`, `ConstraintConflict`, `ConflictDetector`, `OrToolsSolverTest`, `FutureRouteTest`,
`OptimizationBenchmark`, `.github/workflows/osrm-real.yml`, `OPTIMIZATION_PLAN.md` (§5, §6, §9, §11 nova),
`INTEGRATION_REQUIREMENTS.md`, `GEOCODING_RESEARCH.md` (§6–7 novas), `OPTIMIZATION_BENCHMARK.md`, `CHANGELOG.md`,
`BACKLOG.md`, `ROADMAP.md`, `README.md`, `CLAUDE.md` (corrigido: dizia "Fase 1 em andamento"), `PROJECT_CONTEXT.md`.
Ciclo 2.4: `AddressText` (interface nomeada `text`), `ARCHITECTURE.md`, `GEOCODING_RESEARCH.md` §8, `.gitignore`.

### Decisões técnicas
- Espera custa via folga, não span (objetivo = validador).
- Janela obrigatória como penalidade **só na busca**, julgamento sempre rígido.
- Liberação nativa explícita; `FailException` ⇒ sem solução.
- Reotimização: relaxar restrição obrigatória só com decisão explícita do usuário.
- Concorrência sem fila (recusa imediata).

### Alternativas consideradas
- Trocar só a estratégia inicial (LOCAL/PARALLEL_CHEAPEST_INSERTION): melhora até 50 paradas, falha em 100–200.
- Arco zero + span: objetivo correto, mas sem custo de arco a busca GLS perde guia; descartado.
- Liberar memória confiando no GC: medido, não funciona na prática.

### MCPs e ferramentas
- **Context7:** OR-Tools (dimensões, folga). A documentação não cobre a posse de memória no Java, então conferi o
  bytecode do jar com `javap`.
- **Busca web + listagem do FTP do IBGE + nota metodológica (PDF):** CNEFE.
- GitHub MCP: não configurado. REA: não aplicável.

### Testes executados
- Regressões antes/depois: objetivo (2/5 falhavam → 5/5), reotimização (2/2 falhavam → novos 11/11).
- `./mvnw -B verify`: **BUILD SUCCESS — 283 unitários + 92 de integração, 0 falhas**; 4 pulados (OSRM real). Eram
  265 + 92: +18 testes (objetivo 5, reotimização +7, solver +3, limitador 2, janelas viáveis 1).
- **Depois do ciclo 2.4:** `./mvnw -B verify` **BUILD SUCCESS — 283 unitários + 108 de integração (+16 do geocodificador),
  0 falhas**, 4 pulados (OSRM real), em 1 min 09 s. (A execução anterior levou ~13 min; causa não investigada —
  provavelmente concorrência com outros processos na máquina.)
- `OsrmContractIT` contra o OSRM local: **4/4 passaram**.
- Sob demanda: `OrToolsStressProbe` (antes/depois), `FirstSolutionExperiment`, benchmark DURATION com OSRM.

### Estado atual
Funciona e está testado: otimizador corrigido, reotimização correta, limitador de concorrência, workflow endurecido,
geocodificação local sobre o CNEFE de São Paulo + Campinas (sem API).
Ainda não: API de otimização e de geocodificação, geocodificação na importação, app.

### Riscos
| # | Risco |
|---|---|
| R1 | **Licença comercial do CNEFE não confirmada** (possível CC BY-ND) |
| R2 | Precisão posicional do CNEFE não publicada pelo IBGE; a referência OSM mostra 5% dos `MATCHED` a > 150 m, sem como saber qual fonte erra sem campo |
| R2b | Metade de avaliação do OSM parcialmente contaminada para as regras de sinal de risco |
| R2c | Cobertura só São Paulo + Campinas; demais cidades = `OUT_OF_COVERAGE` |
| R3 | Penalidade de busca (100.000/s) e de preferência (10/s) escolhidas por experimento, não calibradas em campo |
| R4 | GLS com limite de tempo continua não determinístico |
| R5 | Uma resolução = 1 núcleo pelo limite inteiro: servidor pequeno atende poucas otimizações simultâneas |
| R6 | `protobuf-java` 4.36.2 × 4.33.1 do OR-Tools (inalterado) |
| R7 | Workflow `osrm-real` nunca rodou no GitHub; actions fixadas por tag, não por SHA |
| R8 | Causa da lentidão de 5 h do benchmark de 2026-12-13 não determinada |

### Decisões pendentes (PO / CTO)
1. **Licença comercial do CNEFE:** quem confirma (IBGE ou jurídico) antes de produção.
2. Autorizar contas de teste em ≥ 2 provedores externos para o benchmark comparativo (só locais públicos).
3. Ampliar a base (estado de SP, 1,0 GB) ou manter só a área do OSRM.
4. Aprovar a penalidade na busca para janelas obrigatórias e o limiar 0,70 de geocodificação.
5. Executar o workflow `osrm-real` (minutos do Actions).
6. Pendências anteriores: provedor de e-mail, valores dos planos, atalho de entrega, retenção, RAM do Docker.

### Próxima etapa sugerida (sem avançar)
Geocodificar na importação (cada linha recebe candidatos; `NEEDS_REVIEW`/`AMBIGUOUS` aparecem na revisão), confirmar
agrupamentos por geografia (§7), medir a detecção dos limites de encaixe com pontos deslocados; depois o ciclo 2.5 (API
de otimização assíncrona). Nada disso começa sem revisão.

### Contexto técnico para revisão
- `optimization/strategy/OrToolsSolver.java` (folga, penalidade na busca, `delete()`, `FailException`).
- `optimization/FutureRoute.java`, `ConstraintConflict.java`.
- `docs/architecture/OPTIMIZATION_PLAN.md` §11; `docs/research/OPTIMIZATION_BENCHMARK.md` (topo);
  `docs/research/GEOCODING_RESEARCH.md` §6–8.
- `geocoding/infra/CnefeGeocoder.java`, `db/migration/V8__geo_cnefe.sql`, `infrastructure/geocoding/`.
- Nenhum dado pessoal de destinatário, endereço de cliente ou token usado. Downloads: só os dois arquivos do CNEFE
  autorizados (+ `osmium-tool` em contêiner temporário). Nenhuma despesa ou deploy.
