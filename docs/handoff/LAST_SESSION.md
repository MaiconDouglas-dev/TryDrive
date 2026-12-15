# Última sessão — 2026-12-15 (Fase 2, ciclo 2.3: OR-Tools + CTO REVIEW 003)

_Contexto: [`PROJECT_CONTEXT.md`](PROJECT_CONTEXT.md). Handoff anterior: [ciclo 2.2](SESSION_2026-12-13_FASE2_CICLO2_2.md)._

## HANDOFF — CHATGPT CTO

**Projeto:** Delivery Intelligence (nome interno provisório). Repositório privado `MaiconDouglas-dev/TryDrive`, base
`6e719dc` (ciclo 2.2). Trabalho deste ciclo no branch `feat/ortools`, **ainda não commitado**.

**Fase atual:** Fase 2 — Routing Engine, ciclo 2.3, executado conforme a CTO REVIEW 003. Ciclo 2.4 **não iniciado**.

**Objetivo da sessão:** integrar o Google OR-Tools com validação independente e comparação justa com as baselines;
separar restrições obrigatórias de preferências; preparar a reotimização; medir com matrizes sintéticas e do OSRM
real (10–200 paradas), incluindo memória nativa; pesquisar geocodificação para o ciclo 2.4.

### Implementação realizada (requisitos 1–13 da revisão)
| # | Requisito | Como ficou |
|---|---|---|
| 1 | OR-Tools estável, ARM64 e Linux x86-64 | `ortools-java` **9.15.6755** (a 10.0.0-rc1 foi descartada). Os 5 nativos vêm excluídos; perfis Maven (`ortools-darwin-aarch64`, `ortools-linux-x86-64`, `ortools-linux-aarch64`) adicionam só o da plataforma do build |
| 2 | Distância e duração total | `Objective.DISTANCE` / `DURATION`; duração usa custo de *span* (inclui atendimento e espera) |
| 3 | Atendimento, espera, janelas | Dimensão de tempo com folga (= espera); atendimento somado no nó de saída; janela obrigatória = limite rígido da variável; preferência = limite superior *soft* com penalidade por segundo |
| 4 | Origem, destino aberto, fixo, retorno | `EndMode.RETURN_TO_START`, `FIXED_END`, `OPEN` (nó fictício de fim com custo zero) |
| 5 | Travas e trechos inalcançáveis | Dimensão de posição constante para travas e paradas visitadas; arcos `UNREACHABLE` removidos do domínio de `nextVar` (o solver nunca os escolhe) |
| 6 | Obrigatório × preferência | `Visit.windowHard`; `Violation.Kind {HARD, SOFT}`; `PREFERRED_WINDOW_MISSED` (SOFT) + `lateS`. Rota com violação SOFT continua viável |
| 7 | Validação independente | `RouteOptimizer` passa **todas** as candidatas pelo `RouteValidator`, que recalcula tudo só a partir da matriz |
| 8 | Comparação justa | ORIGINAL_ORDER, NEAREST_NEIGHBOR e OR-Tools na **mesma matriz e mesmo objetivo**; mesma pontuação (objetivo + atraso × penalidade) |
| 9 | Preservar a melhor válida | Escolha por (nº de violações obrigatórias, pontuação); empate favorece a baseline |
| 10 | Nunca OPTIMAL sem prova | `OPTIMAL` só se o OR-Tools venceu, status `ROUTING_OPTIMAL` e zero violações. No benchmark: **nenhuma** solução saiu OPTIMAL |
| 11 | Semântica do OSRM | `/table` devolve a distância **da rota mais rápida**, não a menor distância. `DISTANCE` = "menor soma de distâncias entre rotas mais rápidas, dentro da matriz". OPTIMIZATION_PLAN.md §10 |
| 12 | Reotimização | `FutureRoute`: histórico separado, origem = posição atual, janelas deslocadas pelo tempo decorrido, travas reindexadas; `ConflictDetector` devolve conflitos (trava × visitada, janela já fechada, janela impossível, trava × janela, parada inalcançável) em vez de descartar restrições |
| 13 | Memória nativa | Medida em JVM nova por tamanho (`OrToolsMemoryProbe`): ver abaixo |

**Ainda não feito (fora do escopo deste ciclo):** o otimizador **não está exposto na API** e não grava versões de
rota. É uma biblioteca de domínio testada; a ligação com `routes` (endpoint assíncrono, versão, cancelamento) depende
das coordenadas, que só chegam com a geocodificação (2.4).

### Arquivos criados
- `optimization/`: `RouteOptimizer`, `OptimizationResult`, `SolutionQuality`, `SolverLimits`, `FutureRoute`,
  `ConflictDetector`, `ConstraintConflict`, `strategy/OrToolsSolver`.
- Testes: `OrToolsSolverTest` (8), `RouteOptimizerTest` (6), `FutureRouteTest` (4), `OptimizationBenchmark` e
  `OrToolsMemoryProbe` (sob demanda), `routing/osrm/OsrmTestAccess`.
- `.github/workflows/osrm-real.yml` (disparo manual).
- `docs/research/OPTIMIZATION_BENCHMARK.md`, `docs/research/GEOCODING_RESEARCH.md`.

### Arquivos modificados
`pom.xml`, `Visit`, `RouteEvaluation`, `RouteValidator`, `RouteValidatorTest`, `OPTIMIZATION_PLAN.md`,
`INTEGRATION_REQUIREMENTS.md`, `CHANGELOG.md`, `BACKLOG.md`, `ROADMAP.md`, `README.md`, `CLAUDE.md`,
`PROJECT_CONTEXT.md`. Handoff anterior arquivado como `SESSION_2026-12-13_FASE2_CICLO2_2.md`.

### Decisões técnicas
- **9.15 e não 10.0.0-rc1:** a revisão pediu versão estável.
- **Nativo por plataforma:** evita ~100 MB de nativos inúteis no jar; o CI (Linux x86-64) ativa o perfil sozinho.
- **`protobuf-java` 4.36.2** (vem do BOM do Spring Boot; o OR-Tools foi compilado com 4.33.1). Runtime mais novo na
  mesma versão principal é suportado e os testes passam; registrado como risco.
- **PATH_CHEAPEST_ARC + GUIDED_LOCAL_SEARCH** com limite por tamanho (2 s ≤ 20, 5 s ≤ 50, 10 s ≤ 100, 20 s > 100),
  configurável em `SolverLimits`.
- **Penalidade de preferência = 10 unidades do objetivo por segundo de atraso** (configurável). Escolha arbitrária
  para o MVP; precisa de calibração com uso real.
- **Comparação só entre soluções válidas:** se uma das duas viola restrição obrigatória, o ganho fica `null` ("—").

### Alternativas consideradas
- Usar o status do solver como prova de qualidade: descartado; só `ROUTING_OPTIMAL` conta e o GLS praticamente nunca
  o devolve.
- Descartar travas ou janelas conflitantes automaticamente: descartado; o `ConflictDetector` devolve o conflito para o
  usuário decidir.
- Distância em linha reta como fallback para trecho inalcançável: proibido pela regra do produto.

### MCPs e ferramentas utilizados
- **Context7:** documentação do OR-Tools (API Java de roteamento, janelas *soft*, dimensões) e do OSRM (`/table`).
- **Busca web:** semântica do `/table` do OSRM e pesquisa de geocodificação (fontes citadas nos documentos).
- **GitHub MCP:** não configurado (token pendente desde a Fase 0).
- **REA:** não aplicável neste ciclo (sem artefato de terceiro para analisar).

### Testes executados
| Comando | Resultado |
|---|---|
| `./mvnw -B verify` | **BUILD SUCCESS — 265 unitários + 92 de integração, 0 falhas**; 4 pulados (OSRM real) |
| `OSRM_URL=… ./mvnw verify -Dit.test=OsrmContractIT` | **4/4 passaram** contra o OSRM local |
| `OptimizationBenchmark` (3 repetições, sintético + OSRM) | 45 linhas, ~5 h 10 min, BUILD SUCCESS |
| `OrToolsMemoryProbe` (10/20/50/100/200, JVM nova cada) | ver tabela de memória |

O teste de força bruta do `OrToolsSolverTest` confirma que, em instâncias pequenas (3 modos de fim × 2 objetivos ×
4 sementes), o OR-Tools encontra o mesmo valor ótimo que a enumeração completa.

### Resultados do benchmark (resumo; completo em `docs/research/OPTIMIZATION_BENCHMARK.md`)
- **OR-Tools venceu e saiu viável em 41 de 45 linhas.** Todas `FEASIBLE_APPROXIMATE`, nenhuma `OPTIMAL`.
- **Ganho sobre o vizinho mais próximo:** 0,7% a 23,6%. Rotas dispersas: ~4–12% em duração e 12–21% em distância
  (OSRM, 200 paradas, distância: **21,4%**). Rotas concentradas: 1–10%.
- **Ganho sobre a ordem original:** 25–94%, mas a ordem original é aleatória; o número relevante é o do vizinho.
- **Janelas conflitantes com 100 e 200 paradas (4 linhas):** nenhuma estratégia cumpriu todas as janelas
  obrigatórias. O sistema devolveu a melhor alternativa (vizinho mais próximo) **marcada `INFEASIBLE`** com 6–13
  violações obrigatórias listadas. É o comportamento exigido, mas o gerador provavelmente cria instâncias impossíveis
  (janelas "0 até 6–10 h" em rotas de 15–32 h). O cenário mede mais o gerador que o solver.
- **Tempo:** ≈ limite configurado; algumas rodadas de 100–200 paradas terminaram antes (mediana 4,8–9,5 s, limite 20 s).
- **Memória (JVM nova por tamanho):**

| Paradas | Carga da lib nativa | Pico na resolução (processo) | Nativo na resolução ≈ |
|---|---|---|---|
| 10 | ~7 MB | 20 MB | 4 MB |
| 50 | ~6 MB | 26 MB | 8 MB |
| 100 | ~7 MB | 27 MB | 11 MB |
| 200 | ~7 MB | 35 MB | 14 MB |

A medição de RSS dentro do benchmark principal (mesma JVM) deu ~0 e **não serve** para memória nativa: a JVM reutiliza
memória já reservada. Por isso existe o `OrToolsMemoryProbe`.

### Preparação do ciclo 2.4 (pesquisa, nada integrado)
- **Geocodificação:** `docs/research/GEOCODING_RESEARCH.md`. Recomendação preliminar: base própria a partir do
  **IBGE CNEFE 2022** (coordenadas de todos os endereços do Censo, dado público) em PostGIS, com provedor comercial só
  como reserva, escolhido por benchmark e termos de uso. O próprio CNEFE serve de verdade de campo para o benchmark,
  **sem usar endereço real de cliente**. Licença do CNEFE e tamanho do download ainda precisam ser confirmados.
- **Limites de encaixe** (hipóteses experimentais da revisão, configuráveis): urbano > 50 m sinaliza, > 150 m exige
  revisão conforme a confiança; rural a definir (proposta > 150 m / > 500 m). Calibrar com o CNEFE.
- **Confirmação geográfica dos agrupamentos:** chave textual continua preliminar; com coordenadas, grupo dentro de
  um raio (hipótese 30 m) e com precisão de imóvel vira `GEO_CONFIRMED`; senão "precisa revisão". Nada se funde ou
  se separa em silêncio; pino manual (`MANUAL`) tem precedência.
- **Workflow opcional `osrm-real`:** baixa o extrato, recorta, prepara e testa o OSRM no GitHub; o benchmark roda com
  1 repetição (~2 h estimadas a partir da execução local; limite de 300 min). **Não executado.** O CI padrão
  continua sem OSRM.

### Estado atual
- Funciona e está testado: otimização completa (OR-Tools + baselines + validação independente), modelo de
  reotimização e detecção de conflitos, OSRM real local com recorte SP + Campinas.
- Não funciona ainda: otimização pela API, geocodificação, app.

### Problemas, riscos e limitações
| # | Item |
|---|---|
| R1 | `protobuf-java` 4.36.2 × 4.33.1 do OR-Tools: funciona, mas um bump futuro do Spring Boot pode quebrar; os testes do solver pegam isso |
| R2 | GLS com limite de tempo não é determinístico; a mesma instância pode dar soluções diferentes (variação não medida). O validador garante a correção, não a repetibilidade |
| R3 | Gerador de janelas conflitantes cria instâncias provavelmente impossíveis em 100–200 paradas |
| R4 | 3 repetições por linha: p95 ≈ máximo; benchmark leva ~5 h e não cabe no CI padrão |
| R5 | Penalidade de preferência (10/s) arbitrária |
| R6 | 20 s para 200 paradas exige otimização assíncrona antes de ir para a API |
| R7 | Workflow opcional não executado; Sudeste inteiro não medido (Docker segue com 8 GB) |
| R8 | Durações sem trânsito; moto roteada como carro; pontos sintéticos, não listas reais |

### Decisões pendentes (PO / CTO)
1. **Aprovar o ciclo 2.3** e autorizar o início do 2.4 (geocodificação).
2. **CNEFE:** autorizar o download (por UF, começando por SP) depois que eu confirmar tamanho e licença.
3. **Penalidade de preferência e limites de tempo** do solver: manter os valores atuais no MVP?
4. **Executar o workflow `osrm-real`** no GitHub (gasta minutos do Actions do repositório privado).
5. Pendências anteriores continuam abertas: provedor de e-mail, valores dos planos, atalho de entrega, retenção de
   dados, aumento da memória do Docker para 12 GB.

### Próxima etapa sugerida (sem avançar automaticamente)
Ciclo 2.4: confirmar licença e tamanho do CNEFE; montar a base de geocodificação em PostGIS para SP; benchmark de
acerto por número com ruído sintético; calibrar os limites de encaixe; confirmação geográfica dos agrupamentos.
Depois disso, ligar o otimizador à API (assíncrono, com versão da rota e cancelamento).

### Contexto técnico para revisão
- Código: `services/backend/src/main/java/br/dev/deliveryintelligence/optimization/` (`RouteOptimizer`,
  `strategy/OrToolsSolver`, `FutureRoute`, `ConflictDetector`).
- Tabela completa do benchmark: apêndice de `docs/research/OPTIMIZATION_BENCHMARK.md`.
- Nenhum dado pessoal, token ou endereço real foi usado ou registrado. Nenhuma despesa ou deploy.
