# Plano do ciclo 2.3 — Otimização com Google OR-Tools

_2026-12-13 · CTO REVIEW 002, Missão 3 · ADR-0005 · Status: **implementado no ciclo 2.3** (CTO REVIEW 003) — ver §9 e
`docs/research/OPTIMIZATION_BENCHMARK.md`._

## 1. Dependência
| Artefato (Maven Central) | Versão | Tamanho | Observação |
|---|---|---|---|
| `com.google.ortools:ortools-java` | **9.15.6755** | ~2,4 MB | API Java (JNI) |
| `ortools-darwin-aarch64` | 9.15.6755 | ~19 MB | dev no Mac M5 |
| `ortools-linux-aarch64` / `ortools-linux-x86-64` | 9.15.6755 | ~25 / ~26 MB | CI (GitHub Actions x86-64) e produção |

`10.0.0-rc1` é a mais recente no Central e **não** será usada (release candidate; ADR-0005). Licença Apache-2.0.
Biblioteca nativa: imagem Docker de produção precisa ser glibc (Debian/Ubuntu), não Alpine/musl.

## 2. Modelo (1 veículo)
Entrada = `OptimizationProblem` + `TravelMatrix` já existentes (ciclo 2.1). O OR-Tools é só mais uma
`SequenceStrategy`; **toda** saída passa pelo `RouteValidator` independente.

| Situação | Como modelar no OR-Tools |
|---|---|
| Retorno à origem | `RoutingIndexManager(n, 1, depot=0)` — início e fim no nó 0 |
| Destino fixo | `RoutingIndexManager(n, 1, starts={0}, ends={n+1})` com o ponto final como nó próprio |
| Destino aberto | nó fictício de fim: arcos de qualquer visita → fim com custo 0; do fim para qualquer nó, proibidos |
| Trecho inalcançável | arco proibido (`nextVar(i).removeValue(j)`), nunca custo inventado; sem caminho possível ⇒ `INFEASIBLE` |
| Menor distância | custo do arco = distância da matriz |
| Menor duração total | dimensão `Time`: trânsito = deslocamento + atendimento do nó de origem; **folga = espera** permitida; custo = duração total da rota (span do veículo), o que inclui espera e atendimento |
| Janelas de horário | `cumulVar(nó).setRange(início, fim)` na dimensão `Time` (rígida). Modo "janelas prioritárias": janela suave com penalidade (`setCumulVarSoftUpperBound`) para devolver a melhor rota com violações explícitas quando a rígida não tem solução |
| Posição travada | dimensão contadora `Position` (+1 por visita) e `cumulVar(nó).setValue(posição)` |
| Menor custo | distância × custo/km do veículo (centavos com 2 casas, ciclo 3) |
| Equilíbrio | soma ponderada distância/duração/custo, pesos configuráveis (a validar com dados reais) |
| Limite de processamento | `RoutingSearchParameters.time_limit` por faixa de paradas (proposta: 2 s ≤ 20, 5 s ≤ 50, 10 s ≤ 100, 20 s ≤ 200), configurável e com teto por plano |

Busca: primeira solução `PATH_CHEAPEST_ARC`, melhoria `GUIDED_LOCAL_SEARCH`.

## 3. Qualidade — nunca "ótima" sem prova
| Status do OR-Tools | Validador | Qualidade gravada |
|---|---|---|
| `ROUTING_OPTIMAL` | sem violações | `OPTIMAL` (raro em roteamento; GLS não prova otimalidade) |
| `ROUTING_SUCCESS` / `PARTIAL_SUCCESS…` (parou por tempo) | sem violações | `FEASIBLE_APPROXIMATE` |
| qualquer | com violações | `INFEASIBLE` + lista de violações |
| `FAIL`, `FAIL_TIMEOUT`, `INFEASIBLE`, `INVALID` | — | sem solução do OR-Tools; devolve a melhor baseline válida, rotulada como baseline |

## 4. Comparação obrigatória
Cada execução roda `ORIGINAL_ORDER`, `NEAREST_NEIGHBOR` e OR-Tools sobre **a mesma matriz** e registra, para cada
uma: distância, duração total (deslocamento + espera + atendimento), violações e tempo de cálculo. A resposta mostra
o ganho sobre a ordem original. Se o OR-Tools não vencer a melhor baseline válida, a baseline é a proposta.

## 5. Benchmarks (US-605)
10, 20, 50, 100 e 200 paradas; sementes fixas; duas fontes de matriz: (a) sintética (rotulada) e (b) **OSRM real**
com pontos aleatórios em São Paulo (ciclo 2.2). Métricas: tempo de cálculo (mediana/p95), memória (heap Java antes/
depois e RSS do processo — o OR-Tools aloca memória nativa fora do heap), distância, duração, violações, ganho sobre
as baselines. Relatório gerado por teste e versionado em `docs/research/`. GLS com limite de tempo **não é
determinístico**: o relatório traz a variação entre repetições em vez de prometer o mesmo número.

## 6. Reotimização (implementação no 2.5; desenho agora)
- **Histórico e futuro separados.** Paradas já visitadas (nenhuma encomenda aberta) saem do problema e ficam na ordem
  em que aconteceram (eventos); não entram na matriz nem nos totais futuros.
- **Nova origem = posição atual do entregador** (GPS com horário, enviado pelo app). Sem GPS: a última parada concluída,
  rotulada como aproximação. O trecho já percorrido não é recalculado como deslocamento futuro.
- **Relógio:** janelas convertidas para "segundos a partir de agora"; janela já encerrada vira violação conhecida antes de
  otimizar, não surpresa depois.
- **Travas reindexadas:** posição travada `p` passa a valer `p − (visitadas antes dela)` no problema futuro.
- Nova `RouteVersion(kind = REOPTIMIZED)` com explicação estruturada das mudanças (US-607).

## 7. Conflitos de restrição (investigação)
Verificador **antes** de otimizar, que devolve os conflitos em vez de descartar restrições em silêncio:
| Conflito | Exemplo | Tratamento proposto |
|---|---|---|
| Trava × parada visitada | travada na posição 2, mas a posição 2 já foi visitada por outra | trava inválida no futuro: reindexar; se impossível, reportar e pedir decisão |
| Trava × janela | travada em 1º com janela 15h–16h | espera longa permitida (folga); se ultrapassar o limite de espera, reportar |
| Trava × trava | duas travas impossíveis pela matriz (inalcançável entre elas) | `INFEASIBLE` com o par apontado |
| Janela × janela | duas janelas que, pela matriz, não cabem na mesma rota | modo janelas prioritárias: melhor rota + violações |
| Janela já vencida | reotimização às 17h com janela até 16h | violação conhecida, parada continua na rota, usuário decide |
| Visitada com trava | trava de uma parada já concluída | ignorada (é histórico) e informada |

## 8. Fora do ciclo 2.3
API pública de otimização, processamento assíncrono, cancelamento e reotimização (2.5); geocodificação (2.4).

## 9. Como ficou no ciclo 2.3
- `OrToolsSolver` (estratégia OR-Tools) e `RouteOptimizer` (roda as 3 estratégias na mesma matriz e objetivo, valida
  todas e escolhe a melhor válida; empate favorece a baseline). `SolutionQuality`: `OPTIMAL` só com
  `ROUTING_OPTIMAL` **e** zero violações.
- **Obrigatório × preferência:** `Visit.windowHard`. Janela obrigatória perdida ⇒ `TIME_WINDOW_MISSED` (HARD, rota
  inviável). Janela de preferência perdida ⇒ `PREFERRED_WINDOW_MISSED` (SOFT) + segundos de atraso (`lateS`), que
  custam `softWindowPenaltyPerSecond` (padrão 10 unidades do objetivo por segundo) no OR-Tools **e** na escolha final.
- Paradas visitadas entram como posição fixa na otimização completa; na reotimização saem do problema
  (`FutureRoute`, origem = posição atual, janelas deslocadas, travas reindexadas, `ConflictDetector`).
- Nativo: Maven baixa só o da plataforma (perfis `ortools-darwin-aarch64`, `ortools-linux-x86-64`,
  `ortools-linux-aarch64`). `protobuf-java` sobe para 4.36.2 pelo BOM do Spring Boot (OR-Tools compilado com 4.33.1 —
  runtime mais novo na mesma versão principal é suportado; testes passam).
- GLS normalmente usa o limite de tempo inteiro; no benchmark, algumas rodadas de 100–200 paradas terminaram antes (mediana 4,8–9,5 s com limite de 20 s). O limite é teto, não duração garantida.
- O otimizador ainda **não está exposto na API** nem grava versões de rota: é uma biblioteca de domínio testada. A ligação com `routes` (endpoint assíncrono, versão da rota, cancelamento) entra depois da geocodificação.

## 10. Semântica das distâncias do OSRM (CTO REVIEW 003, item 11)
A documentação do OSRM é explícita: as distâncias do `/table` **não** são as menores distâncias entre os pontos, e
sim **as distâncias das rotas mais rápidas** (o perfil `car` otimiza por duração) —
[OSRM HTTP API](https://github.com/project-osrm/osrm-backend/blob/master/docs/http.md#table-service). Consequências:
- O objetivo `DISTANCE` minimiza a soma das distâncias **dos trechos mais rápidos** entre as paradas, não a menor
  quilometragem viária possível. O app deve dizer "menor distância entre as rotas mais rápidas", não "menor distância".
- A otimização só enxerga os pontos da matriz (partida, paradas, fim): "melhor" é relativo a esse conjunto.
- Para menor quilometragem de fato seria preciso um perfil com `weight_name = 'distance'` (dataset separado, outro
  pré-processamento). Fica como opção a avaliar se o custo/km pesar mais que o tempo para o entregador.
- Durações são "free-flow" (sem trânsito real) e devem ser rotuladas como estimativa.

