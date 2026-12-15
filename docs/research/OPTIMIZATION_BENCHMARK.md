# Benchmark de otimização — OR-Tools × baselines (ciclo 2.3)

> Medido em 2026-12-13/14, no MacBook Apple M5 (arm64, 10 CPUs, 16 GB), Java 21.0.12.1, OR-Tools 9.15.6755,
> OSRM v26.11.0 com o recorte SP + Campinas. **Nada aqui é estimado:** todos os números saíram das execuções
> descritas abaixo. Tabela bruta: `services/backend/target/optimization-benchmark.md` (não versionada).

## ⚠️ Rodada de 2026-12-15 (CTO REVIEW 004) — substitui as conclusões de duração e janelas abaixo

Depois das correções da CTO REVIEW 004 (objetivo DURATION sem contar deslocamento duas vezes; penalidade na busca para
janelas obrigatórias; `delete()` dos objetos nativos), **todas as linhas de objetivo DURATION foram repetidas** (40
linhas, 3 repetições, sintético + OSRM real), mais o cenário novo **JANELAS_VIAVEIS** (janelas obrigatórias montadas em
volta de uma rota que existe: viabilidade garantida por certificado). Linhas de objetivo DISTANCE não foram repetidas:
não têm janelas e não dependem de nenhuma das correções. Duração da rodada: ~23 min (a de 2026-12-13 levou ~5 h; causa
não determinada — candidatos: amostragem de RSS por `ps` a cada 50 ms, memória nativa acumulada sem `delete()`, Mac em
repouso).

```bash
./mvnw test -Dtest=OptimizationBenchmark -Dbenchmark=true -Dbenchmark.objectives=DURATION \
  -Dbenchmark.out=optimization-benchmark-004.md -DOSRM_URL=http://127.0.0.1:5000
```

### O que mudou nas conclusões
1. **Janelas conflitantes com 100 e 200 paradas não eram impossíveis.** Na rodada anterior saíram `INFEASIBLE` em
   todas as estratégias, e este relatório atribuiu isso ao gerador. **Estava errado:** com o modelo corrigido, o
   OR-Tools achou rota sem nenhuma violação obrigatória nas 4 linhas (sintético e OSRM). O problema era a busca com
   limite rígido, que não achava solução inicial.
2. **JANELAS_VIAVEIS:** rota viável em 10/10 linhas, sempre com duração ≤ à do certificado (ex.: 200 paradas
   sintéticas 1.379,9 × 1.386,2 min; OSRM 1.235,5 × 1.278,7 min).
3. **Ganhos agora separados** em Δ distância, Δ duração e Δ pontuação. Onde há preferências de horário, a pontuação
   melhora muito mais que a distância ou a duração — e **pode haver aumento físico**: em JANELAS_CONFLITANTES OSRM
   20 paradas, contra o vizinho mais próximo, a rota escolhida tem **+23,9% de distância e +16,4% de duração**, mas
   −83,9% de pontuação, porque atende muito mais preferências no horário. Isso é troca de km por pontualidade, **não
   economia**.
4. **Sem janelas, ganho físico sobre o vizinho mais próximo (DURATION):** duração −1,1% a −17,7%; distância −0,7% a
   −27,6%. Tipicamente −5% a −13% em duração. Números quase iguais aos de 2026-12-13, como esperado (sem espera, o
   erro do objetivo pesava pouco: só reordenava empates entre deslocamento e span).
5. **Nenhuma solução `OPTIMAL`**: todas `FEASIBLE_APPROXIMATE` (GLS termina por tempo).
6. **Tempo:** a mediana passou a ser exatamente o limite (2/5/10/20 s) em todas as linhas.

### Por que a penalidade na busca (`FirstSolutionExperiment`, JANELAS_VIAVEIS sintético, limite padrão)

| Paradas | Estratégia inicial | Viável | Duração (min) | Certificado (min) | Solver (ms) |
|---|---|---|---|---|---|
| 20 | PATH_CHEAPEST_ARC, rígida | não achou | — | 140.4 | 2033 |
| 20 | LOCAL_CHEAPEST_INSERTION, rígida | sim | 130.0 | 140.4 | 2001 |
| 20 | PARALLEL_CHEAPEST_INSERTION, rígida | sim | 130.0 | 140.4 | 2000 |
| 20 | PATH_CHEAPEST_ARC, penalidade na busca | sim | 130.0 | 140.4 | 2000 |
| 20 | LOCAL_CHEAPEST_INSERTION, penalidade na busca | sim | 130.0 | 140.4 | 2000 |
| 50 | PATH_CHEAPEST_ARC, rígida | não achou | — | 342.5 | 5001 |
| 50 | LOCAL_CHEAPEST_INSERTION, rígida | sim | 314.3 | 342.5 | 5000 |
| 50 | PARALLEL_CHEAPEST_INSERTION, rígida | não achou | — | 342.5 | 3 |
| 50 | PATH_CHEAPEST_ARC, penalidade na busca | sim | 314.3 | 342.5 | 5000 |
| 50 | LOCAL_CHEAPEST_INSERTION, penalidade na busca | sim | 314.3 | 342.5 | 5000 |
| 100 | PATH_CHEAPEST_ARC, rígida | não achou | — | 656.6 | 10000 |
| 100 | LOCAL_CHEAPEST_INSERTION, rígida | não achou | — | 656.6 | 22 |
| 100 | PARALLEL_CHEAPEST_INSERTION, rígida | sim | 642.5 | 656.6 | 10001 |
| 100 | PATH_CHEAPEST_ARC, penalidade na busca | sim | 642.5 | 656.6 | 10001 |
| 100 | LOCAL_CHEAPEST_INSERTION, penalidade na busca | sim | 642.5 | 656.6 | 10001 |
| 200 | PATH_CHEAPEST_ARC, rígida | não achou | — | 1386.2 | 20002 |
| 200 | LOCAL_CHEAPEST_INSERTION, rígida | não achou | — | 1386.2 | 286 |
| 200 | PARALLEL_CHEAPEST_INSERTION, rígida | não achou | — | 1386.2 | 294 |
| 200 | PATH_CHEAPEST_ARC, penalidade na busca | sim | 1379.9 | 1386.2 | 20001 |
| 200 | LOCAL_CHEAPEST_INSERTION, penalidade na busca | sim | 1379.9 | 1386.2 | 20001 |

Com limite rígido, nenhuma estratégia achou a rota viável que sabidamente existe a partir de 100 paradas (e
PATH_CHEAPEST_ARC não achou nem com 20). Com penalidade na busca, todas acharam. O validador continua tratando atraso
em janela obrigatória como violação HARD, então a mudança afeta só **como** se procura, não **o que** é aceito.
Reproduzir: `./mvnw test -Dtest=FirstSolutionExperiment -Dexperiment=true`.

### Tabela completa da rodada (copiada sem edição de `target/optimization-benchmark-004.md`)

| Fonte | Cenário | Objetivo | Paradas | Escolhida | Qualidade | Distância (km) | Duração total (min) | Desloc. (min) | Atend. (min) | Espera (min) | Atraso pref. (min) | Viol. obrig./pref. | × original: Δ dist / Δ dur / Δ pont. | × vizinho: Δ dist / Δ dur / Δ pont. | Certificado (min) | Solver mediana (ms) | Solver p95 (ms) | Heap pico Δ (MB) |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| sintética | CONCENTRADO | DURATION | 10 | OR_TOOLS | FEASIBLE_APPROXIMATE | 7.9 | 40.6 | 13.6 | 27.0 | 0.0 | 0.0 | 0 / 0 | 56.6% / 40.9% / 40.9% | 11.0% / 3.2% / 3.2% | — | 2000 | 2034 | 0 |
| sintética | DISPERSO | DURATION | 10 | OR_TOOLS | FEASIBLE_APPROXIMATE | 122.1 | 226.0 | 198.6 | 27.5 | 0.0 | 0.0 | 0 / 0 | 43.3% / 56.5% / 56.5% | 12.5% / 10.8% / 10.8% | — | 2000 | 2000 | 0 |
| sintética | JANELAS_CONFLITANTES | DURATION | 10 | OR_TOOLS | FEASIBLE_APPROXIMATE | 112.2 | 240.9 | 208.4 | 32.5 | 0.0 | 7.2 | 0 / 1 | 42.0% / 47.2% / 93.9% | 7.5% / 23.5% / 67.9% | — | 2000 | 2000 | 0 |
| sintética | JANELAS_VIAVEIS | DURATION | 10 | OR_TOOLS | FEASIBLE_APPROXIMATE | 32.6 | 88.0 | 56.3 | 29.5 | 2.2 | 0.0 | 0 / 0 | — / — / — | — / — / — | 112.6 | 2000 | 2000 | 0 |
| OSRM | CONCENTRADO | DURATION | 10 | OR_TOOLS | FEASIBLE_APPROXIMATE | 13.7 | 52.8 | 29.6 | 23.2 | 0.0 | 0.0 | 0 / 0 | 53.3% / 36.2% / 36.2% | 20.9% / 10.8% / 10.8% | — | 2000 | 2000 | 0 |
| OSRM | DISPERSO | DURATION | 10 | OR_TOOLS | FEASIBLE_APPROXIMATE | 133.6 | 218.0 | 186.1 | 31.9 | 0.0 | 0.0 | 0 / 0 | 28.5% / 25.2% / 25.2% | 0.7% / 1.1% / 1.1% | — | 2000 | 2000 | 0 |
| OSRM | JANELAS_CONFLITANTES | DURATION | 10 | OR_TOOLS | FEASIBLE_APPROXIMATE | 145.5 | 247.4 | 215.4 | 32.0 | 0.0 | 0.0 | 0 / 0 | 42.4% / 35.4% / 92.5% | -5.3% / -0.5% / 80.9% | — | 2000 | 2000 | 0 |
| OSRM | JANELAS_VIAVEIS | DURATION | 10 | OR_TOOLS | FEASIBLE_APPROXIMATE | 17.9 | 66.3 | 34.3 | 32.0 | 0.0 | 0.0 | 0 / 0 | 34.8% / 20.1% / 82.6% | 11.6% / 5.8% / 81.6% | 74.4 | 2000 | 2000 | 0 |
| sintética | CONCENTRADO | DURATION | 20 | OR_TOOLS | FEASIBLE_APPROXIMATE | 11.0 | 82.7 | 19.0 | 63.6 | 0.0 | 0.0 | 0 / 0 | 59.1% / 32.6% / 32.6% | 13.9% / 3.3% / 3.3% | — | 2000 | 2000 | 0 |
| sintética | DISPERSO | DURATION | 20 | OR_TOOLS | FEASIBLE_APPROXIMATE | 118.3 | 256.0 | 196.0 | 60.0 | 0.0 | 0.0 | 0 / 0 | 54.7% / 64.3% / 64.3% | 15.3% / 17.7% / 17.7% | — | 2000 | 2000 | 0 |
| sintética | JANELAS_CONFLITANTES | DURATION | 20 | OR_TOOLS | FEASIBLE_APPROXIMATE | 138.2 | 306.7 | 238.9 | 67.8 | 0.0 | 0.0 | 0 / 0 | — / — / — | 21.4% / 28.0% / 74.7% | — | 2000 | 2000 | 0 |
| sintética | JANELAS_VIAVEIS | DURATION | 20 | OR_TOOLS | FEASIBLE_APPROXIMATE | 46.1 | 130.0 | 77.9 | 51.4 | 0.7 | 0.0 | 0 / 0 | — / — / — | — / — / — | 140.4 | 2000 | 2000 | 0 |
| OSRM | CONCENTRADO | DURATION | 20 | OR_TOOLS | FEASIBLE_APPROXIMATE | 25.7 | 108.8 | 48.9 | 59.9 | 0.0 | 0.0 | 0 / 0 | 60.8% / 39.6% / 39.6% | 21.3% / 9.5% / 9.5% | — | 2000 | 2000 | 0 |
| OSRM | DISPERSO | DURATION | 20 | OR_TOOLS | FEASIBLE_APPROXIMATE | 164.8 | 315.1 | 251.7 | 63.5 | 0.0 | 0.0 | 0 / 0 | 58.3% / 47.9% / 47.9% | 12.6% / 8.3% / 8.3% | — | 2000 | 2000 | 0 |
| OSRM | JANELAS_CONFLITANTES | DURATION | 20 | OR_TOOLS | FEASIBLE_APPROXIMATE | 280.1 | 421.9 | 364.8 | 57.1 | 0.0 | 50.1 | 0 / 2 | 38.0% / 34.8% / 91.7% | -23.9% / -16.4% / 83.9% | — | 2000 | 2000 | 0 |
| OSRM | JANELAS_VIAVEIS | DURATION | 20 | OR_TOOLS | FEASIBLE_APPROXIMATE | 34.4 | 126.8 | 69.8 | 56.9 | 0.1 | 0.0 | 0 / 0 | — / — / — | — / — / — | 152.5 | 2000 | 2000 | 0 |
| sintética | CONCENTRADO | DURATION | 50 | OR_TOOLS | FEASIBLE_APPROXIMATE | 17.5 | 180.5 | 29.9 | 150.6 | 0.0 | 0.0 | 0 / 0 | 80.8% / 49.5% / 49.5% | 27.6% / 7.6% / 7.6% | — | 5000 | 5001 | 0 |
| sintética | DISPERSO | DURATION | 50 | OR_TOOLS | FEASIBLE_APPROXIMATE | 177.5 | 448.4 | 299.7 | 148.7 | 0.0 | 0.0 | 0 / 0 | 76.8% / 75.2% / 75.2% | 17.9% / 13.0% / 13.0% | — | 5000 | 5000 | 0 |
| sintética | JANELAS_CONFLITANTES | DURATION | 50 | OR_TOOLS | FEASIBLE_APPROXIMATE | 247.0 | 560.6 | 404.8 | 155.7 | 0.0 | 159.0 | 0 / 6 | — / — / — | -12.2% / 4.4% / 83.7% | — | 5000 | 5000 | 0 |
| sintética | JANELAS_VIAVEIS | DURATION | 50 | OR_TOOLS | FEASIBLE_APPROXIMATE | 91.6 | 314.3 | 160.1 | 152.9 | 1.3 | 0.0 | 0 / 0 | — / — / — | — / — / — | 342.5 | 5000 | 5000 | 0 |
| OSRM | CONCENTRADO | DURATION | 50 | OR_TOOLS | FEASIBLE_APPROXIMATE | 37.7 | 254.0 | 88.6 | 165.4 | 0.0 | 0.0 | 0 / 0 | 70.4% / 40.2% / 40.2% | 20.3% / 6.3% / 6.3% | — | 5000 | 5001 | 0 |
| OSRM | DISPERSO | DURATION | 50 | OR_TOOLS | FEASIBLE_APPROXIMATE | 273.1 | 623.7 | 470.2 | 153.4 | 0.0 | 0.0 | 0 / 0 | 76.6% / 64.8% / 64.8% | 13.0% / 9.3% / 9.3% | — | 5000 | 5000 | 0 |
| OSRM | JANELAS_CONFLITANTES | DURATION | 50 | OR_TOOLS | FEASIBLE_APPROXIMATE | 414.9 | 807.4 | 647.0 | 160.3 | 0.0 | 1089.6 | 0 / 12 | — / — / — | -13.4% / -15.8% / 69.7% | — | 5000 | 5000 | 0 |
| OSRM | JANELAS_VIAVEIS | DURATION | 50 | OR_TOOLS | FEASIBLE_APPROXIMATE | 73.0 | 292.8 | 148.0 | 143.4 | 1.4 | 0.0 | 0 / 0 | — / — / — | — / — / — | 313.4 | 5000 | 5000 | 0 |
| sintética | CONCENTRADO | DURATION | 100 | OR_TOOLS | FEASIBLE_APPROXIMATE | 26.2 | 322.0 | 43.3 | 278.7 | 0.0 | 0.0 | 0 / 0 | 82.7% / 46.7% / 46.7% | 20.3% / 3.8% / 3.8% | — | 10000 | 10000 | 0 |
| sintética | DISPERSO | DURATION | 100 | OR_TOOLS | FEASIBLE_APPROXIMATE | 245.6 | 745.4 | 417.0 | 328.5 | 0.0 | 0.0 | 0 / 0 | 82.7% / 78.7% / 78.7% | 21.1% / 13.1% / 13.1% | — | 10000 | 10000 | 0 |
| sintética | JANELAS_CONFLITANTES | DURATION | 100 | OR_TOOLS | FEASIBLE_APPROXIMATE | 454.1 | 1016.5 | 718.6 | 297.9 | 0.0 | 2506.4 | 0 / 21 | — / — / — | — / — / — | — | 10000 | 10000 | 0 |
| sintética | JANELAS_VIAVEIS | DURATION | 100 | OR_TOOLS | FEASIBLE_APPROXIMATE | 200.1 | 642.5 | 340.1 | 292.9 | 9.6 | 0.0 | 0 / 0 | — / — / — | — / — / — | 656.6 | 10000 | 10000 | 0 |
| OSRM | CONCENTRADO | DURATION | 100 | OR_TOOLS | FEASIBLE_APPROXIMATE | 62.4 | 444.9 | 145.9 | 299.0 | 0.0 | 0.0 | 0 / 0 | 78.1% / 48.8% / 48.8% | 19.4% / 6.4% / 6.4% | — | 10000 | 10001 | 0 |
| OSRM | DISPERSO | DURATION | 100 | OR_TOOLS | FEASIBLE_APPROXIMATE | 401.9 | 1001.2 | 708.8 | 292.4 | 0.0 | 0.0 | 0 / 0 | 80.7% / 67.8% / 67.8% | 13.7% / 8.5% / 8.5% | — | 10000 | 10000 | 0 |
| OSRM | JANELAS_CONFLITANTES | DURATION | 100 | OR_TOOLS | FEASIBLE_APPROXIMATE | 630.6 | 1288.9 | 976.0 | 311.5 | 1.4 | 1966.2 | 0 / 17 | — / — / — | — / — / — | — | 10000 | 10001 | 0 |
| OSRM | JANELAS_VIAVEIS | DURATION | 100 | OR_TOOLS | FEASIBLE_APPROXIMATE | 133.2 | 584.4 | 279.1 | 305.0 | 0.3 | 0.0 | 0 / 0 | — / — / — | — / — / — | 591.9 | 10000 | 10000 | 0 |
| sintética | CONCENTRADO | DURATION | 200 | OR_TOOLS | FEASIBLE_APPROXIMATE | 40.2 | 668.1 | 67.9 | 600.1 | 0.0 | 0.0 | 0 / 0 | 87.6% / 48.9% / 48.9% | 8.6% / 1.8% / 1.8% | — | 20000 | 20000 | 2 |
| sintética | DISPERSO | DURATION | 200 | OR_TOOLS | FEASIBLE_APPROXIMATE | 373.2 | 1205.1 | 632.0 | 573.1 | 0.0 | 0.0 | 0 / 0 | 88.2% / 84.2% / 84.2% | 17.8% / 10.8% / 10.8% | — | 20000 | 20000 | 2 |
| sintética | JANELAS_CONFLITANTES | DURATION | 200 | OR_TOOLS | FEASIBLE_APPROXIMATE | 673.1 | 1700.1 | 1096.0 | 604.1 | 0.0 | 11706.1 | 0 / 45 | — / — / — | — / — / — | — | 20000 | 20000 | 2 |
| sintética | JANELAS_VIAVEIS | DURATION | 200 | OR_TOOLS | FEASIBLE_APPROXIMATE | 429.2 | 1379.9 | 760.5 | 597.5 | 21.9 | 0.0 | 0 / 0 | — / — / — | — / — / — | 1386.2 | 20000 | 20000 | 2 |
| OSRM | CONCENTRADO | DURATION | 200 | OR_TOOLS | FEASIBLE_APPROXIMATE | 85.0 | 795.5 | 198.5 | 597.0 | 0.0 | 0.0 | 0 / 0 | 84.5% / 52.2% / 52.2% | 20.4% / 5.0% / 5.0% | — | 20000 | 20001 | 2 |
| OSRM | DISPERSO | DURATION | 200 | OR_TOOLS | FEASIBLE_APPROXIMATE | 586.9 | 1658.5 | 1062.1 | 596.4 | 0.0 | 0.0 | 0 / 0 | 85.6% / 72.8% / 72.8% | 17.4% / 8.6% / 8.6% | — | 20000 | 20000 | 2 |
| OSRM | JANELAS_CONFLITANTES | DURATION | 200 | OR_TOOLS | FEASIBLE_APPROXIMATE | 901.8 | 2116.2 | 1523.3 | 593.0 | 0.0 | 14986.7 | 0 / 41 | — / — / — | — / — / — | — | 20000 | 20001 | 2 |
| OSRM | JANELAS_VIAVEIS | DURATION | 200 | OR_TOOLS | FEASIBLE_APPROXIMATE | 303.2 | 1235.5 | 627.0 | 608.2 | 0.3 | 0.0 | 0 / 0 | — / — / — | — / — / — | 1278.7 | 20000 | 20002 | 2 |

---

# Rodada de 2026-12-13 (ciclo 2.3) — histórico

## Como reproduzir

```bash
# OSRM local no ar (opcional; sem ele só as linhas sintéticas rodam)
docker compose --profile routing up -d osrm
cd services/backend
./mvnw test -Dtest=OptimizationBenchmark -Dbenchmark=true -DOSRM_URL=http://127.0.0.1:5000
# memória nativa, uma JVM nova por tamanho
for n in 10 20 50 100 200; do ./mvnw -q test -Dtest=OrToolsMemoryProbe -Dprobe.stops=$n; done
```

- Sementes fixas (`1000 × paradas + cenário`): a mesma matriz e as mesmas paradas a cada execução.
- Cada linha roda **ORIGINAL_ORDER, NEAREST_NEIGHBOR e OR-Tools sobre a mesma matriz e o mesmo objetivo**, e as
  três soluções passam pelo `RouteValidator` independente. A escolhida é a de menos violações obrigatórias e, em
  empate, menor pontuação (objetivo + atraso em preferências × 10). Empate favorece a baseline.
- 3 repetições por linha. **Com 3 amostras, o "p95" é praticamente o máximo**; a mediana é a do meio.
- Tempo total da execução: **~5 h 10 min** (GLS usa o limite de tempo inteiro em quase todas as rodadas).

## Cenários

| Cenário | O que é |
|---|---|
| CONCENTRADO | Sintético: 2 × 2 km. OSRM: ~3 × 3 km em Pinheiros |
| DISPERSO | Sintético: 20 × 20 km. OSRM: cidade de São Paulo, partida na Sé |
| JANELAS_CONFLITANTES | Disperso + 20% de **preferências** estreitas (30 min) concentradas nas mesmas 2 h e 10% de janelas **obrigatórias** largas (0 a 6–10 h) |
| INALCANCAVEIS | Sintético disperso com ~3% dos trechos sem caminho (não há equivalente OSRM: o motor real encaixa o ponto na via mais próxima, ver OSRM_MEASUREMENTS.md) |

Todas as rotas voltam à origem (`RETURN_TO_START`). Atendimento de 1 a 5 min por parada.

## Resultados resumidos

Ganhos são sobre o valor do objetivo da linha (duração total ou distância). "—" = a comparação não é válida
porque uma das duas soluções viola restrição obrigatória (não se compara rota inválida com rota válida).

| Fonte | Cenário | Obj. | Paradas | Escolhida | Viol. obrig./pref. | Ganho × original | Ganho × vizinho | Solver mediana / máx. (ms) |
|---|---|---|---|---|---|---|---|---|
| sint. | CONCENTRADO | DUR | 10 / 50 / 200 | OR_TOOLS | 0 / 0 | 40.9 / 49.5 / 48.5% | 3.2 / 7.6 / 1.1% | 2000 / 5000 / 5120–13222 |
| sint. | DISPERSO | DIST | 10 / 50 / 200 | OR_TOOLS | 0 / 0 | 50.7 / 79.3 / 89.7% | 12.3 / 11.9 / 18.4% | 2000 / 5000 / 5299–7331 |
| sint. | INALCANCAVEIS | DIST | 10 / 50 / 200 | OR_TOOLS | 0 / 0 | — / — / — (original inviável) | 9.6 / 22.5 / 20.1% | 2000 / 5000 / 9502–20001 |
| OSRM | CONCENTRADO | DUR | 10 / 50 / 200 | OR_TOOLS | 0 / 0 | 36.2 / 40.2 / 51.8% | 10.8 / 6.2 / 4.4% | 2000 / 5000 / 20000 |
| OSRM | DISPERSO | DUR | 10 / 50 / 200 | OR_TOOLS | 0 / 0 | 25.2 / 64.8 / 71.9% | 1.1 / 9.3 / 5.7% | 2000 / 5000 / 4842–20002 |
| OSRM | DISPERSO | DIST | 10 / 50 / 200 | OR_TOOLS | 0 / 0 | 28.5 / 76.7 / 85.7% | 0.7 / 19.4 / 21.4% | 2000 / 5000 / 20000 |
| OSRM | JANELAS_CONFL. | DUR | 10 / 20 / 50 | OR_TOOLS | 0/0 · 0/2 · 0/12 | 92.5 / 91.7 / — | 80.9 / 83.9 / 68.9% | 2000 / 2000 / 5000 |
| ambas | JANELAS_CONFL. | DUR | 100 / 200 | **NEAREST_NEIGHBOR** | **6–13 / 19–47** | — | — | até 20004 |

A tabela completa (45 linhas, com distância, duração total, deslocamento, atendimento, espera, atraso em
preferências, heap) está no Apêndice.

## Leitura honesta dos resultados

1. **Nenhuma solução foi classificada como OPTIMAL.** Com GLS, o OR-Tools termina por limite de tempo e devolve
   `ROUTING_SUCCESS`, que não é prova de otimalidade. Todas as soluções viáveis saíram `FEASIBLE_APPROXIMATE`.
   Em instâncias pequenas o `OrToolsSolverTest` compara com força bruta e o OR-Tools acerta o ótimo, mas isso não
   foi extrapolado para o benchmark.
2. **Ganho sobre o vizinho mais próximo é o número que importa** (a ordem original é aleatória, então ganhos de
   40–90% sobre ela só mostram que otimizar é necessário). Sobre o vizinho mais próximo: **0,7% a 23,6%**,
   tipicamente 4–12% em duração e 12–21% em distância nas rotas dispersas. Em rotas concentradas o vizinho mais
   próximo já é bom (1–10%).
3. **[SUPERADO em 2026-12-15 — ver topo]** **Janelas conflitantes com 100 e 200 paradas ficaram inviáveis em todas as estratégias.** Nem o OR-Tools achou
   solução que cumprisse todas as janelas obrigatórias dentro do tempo; o sistema então devolveu a melhor
   alternativa (vizinho mais próximo, menos violações) **marcada como `INFEASIBLE`**, com as violações listadas.
   Isso é o comportamento exigido (nunca apresentar rota inválida como válida), mas mostra um limite real: o
   gerador cria janelas obrigatórias "0 até 6–10 h" em rotas que duram 15–32 h — muitas são de fato impossíveis.
   O cenário mede mais o gerador do que o solver; ver risco R3.
4. **Preferências vs. obrigações estão separadas.** Em JANELAS_CONFLITANTES até 50 paradas, todas as janelas
   obrigatórias foram cumpridas; as violações restantes são só de preferência (`PREFERRED_WINDOW_MISSED`), e os
   ganhos dessas linhas incluem a penalidade de atraso (10 pontos por segundo). Por isso ganhos de 90% aparecem
   ali: a ordem original acumulava horas de atraso em preferências.
5. **Tempo de resolução ≈ limite configurado** (2/5/10/20 s). Algumas rodadas de 100–200 paradas terminaram antes
   (mediana 4,8–9,5 s com limite de 20 s) — o GLS pode encerrar a busca mais cedo. Para o app, 20 s em 200 paradas
   é aceitável só se a otimização for assíncrona (US de processamento assíncrono, ver INTEGRATION_REQUIREMENTS.md).
6. **O GLS com limite de tempo não é determinístico:** a busca para onde o relógio mandar, então a mesma instância
   pode dar soluções diferentes entre execuções (não medi essa variação; a tabela registra a última repetição).
   O validador cobre a correção: a resposta é sempre validada, nunca confiada.

## Memória

### Medição no benchmark principal (limitada)

O benchmark amostra heap e RSS a cada 50 ms **na mesma JVM** de todas as rodadas. O RSS Δ deu ~0 MB em quase todas
as linhas: depois das primeiras rodadas o processo já reservou a memória e as rodadas seguintes a reutilizam,
então a variação some. **Esse número não serve para estimar memória nativa** — registrado como limitação.

### Resoluções consecutivas e simultâneas (`OrToolsStressProbe`, 2026-12-15)

Antes e depois do `delete()` explícito dos objetos nativos (CTO REVIEW 004). Sem ele, o RSS cresce a cada resolução
e não volta nem depois de GC e finalização. Com ele, fica estável. Saída bruta:

### sem delete() — 300 resoluções consecutivas (50 paradas, limite 200 ms)

| Resoluções | RSS (MB) | Heap usado (MB) |
|---|---|---|
| 0 | 174 | 16 |
| 50 | 311 | 24 |
| 100 | 486 | 32 |
| 150 | 593 | 17 |
| 200 | 615 | 25 |
| 250 | 639 | 33 |
| 300 | 763 | 41 |
| depois de GC + finalização | 750 | 14 |

### sem delete() — simultâneas (100 paradas, limite 2 s cada)

| Em paralelo | Tempo de parede (ms) | Maior tempo de uma (ms) | CPU do processo (s) | RSS pico (MB) | Todas com solução |
|---|---|---|---|---|---|
| 1 | 2009 | 2001 | 2.0 | 751 | sim |
| 2 | 2003 | 2000 | 4.0 | 753 | sim |
| 4 | 2003 | 2000 | 7.9 | 753 | sim |
| 8 | 2004 | 2000 | 16.0 | 761 | sim |

### com delete() — 300 resoluções consecutivas (50 paradas, limite 200 ms)

| Resoluções | RSS (MB) | Heap usado (MB) |
|---|---|---|
| 0 | 173 | 14 |
| 50 | 155 | 22 |
| 100 | 163 | 30 |
| 150 | 169 | 17 |
| 200 | 170 | 25 |
| 250 | 171 | 33 |
| 300 | 175 | 41 |
| depois de GC + finalização | 163 | 14 |

### com delete() — simultâneas (100 paradas, limite 2 s cada)

| Em paralelo | Tempo de parede (ms) | Maior tempo de uma (ms) | CPU do processo (s) | RSS pico (MB) | Todas com solução |
|---|---|---|---|---|---|
| 1 | 2007 | 2001 | 2.0 | 166 | sim |
| 2 | 2003 | 2000 | 4.0 | 169 | sim |
| 4 | 2003 | 2000 | 8.0 | 179 | sim |
| 8 | 2004 | 2001 | 15.9 | 201 | sim |


Leitura: o crescimento sem `delete()` é memória nativa retida até o finalizer do GC rodar (e o alocador não a
devolveu ao sistema nem depois). Não chamamos de "vazamento" no sentido estrito: os objetos eram finalizáveis; o
problema é que dependiam do GC, que quase não roda porque o heap Java mal cresce. Cada resolução ocupa ~1 núcleo pelo
limite inteiro (CPU do processo ≈ nº de resoluções simultâneas × 2 s).

### Medição em JVM nova por tamanho (`OrToolsMemoryProbe`)

Uma JVM nova por tamanho, sintético disperso, objetivo duração, limite de tempo padrão. RSS lido por `ps`.

| Paradas | RSS base (MB) | Carga da lib nativa Δ (MB) | Pico na resolução Δ (MB) | Heap Δ (MB) | Nativo na resolução ≈ (MB) | Solver (ms) |
|---|---|---|---|---|---|---|
| 10 | 111 | 7 | 20 | 16 | 4 | 2045 |
| 20 | 112 | −4* | 21 | 14 | 7 | 2034 |
| 50 | 112 | 6 | 26 | 18 | 8 | 5035 |
| 100 | 111 | 7 | 27 | 16 | 11 | 10036 |
| 200 | 112 | 7 | 35 | 21 | 14 | 20038 |

\* Ruído da medição por `ps` (o RSS oscila alguns MB com coleta de lixo).

**Conclusão:** a biblioteca nativa custa ~7 MB ao carregar, e uma resolução de 200 paradas acrescenta ~35 MB ao
processo, ~14 MB dos quais fora do heap Java. A memória do OR-Tools não é o gargalo; o OSRM e o PostgreSQL são.
Limite: é a medida de **uma** resolução por vez; otimizações simultâneas somam (ver limite de concorrência em
INTEGRATION_REQUIREMENTS.md).

## Semântica das distâncias (item 11 da CTO REVIEW 003)

- O `/table` do OSRM devolve, para cada par, a duração **e a distância da rota mais rápida**, não a menor
  distância possível entre os dois pontos.
- Portanto o objetivo `DISTANCE` minimiza a soma das distâncias **das rotas mais rápidas entre paradas**. Isso é
  "menor distância dentro da matriz usada", **não** garantia de menor distância viária global.
- Para o produto isso é adequado (ninguém dirige pelo caminho mais curto e lento), mas a UI e o copiloto não
  podem prometer "menor quilometragem possível". Detalhes em OPTIMIZATION_PLAN.md §10.

## Riscos e limitações

| # | Risco / limitação | Efeito | Ação proposta |
|---|---|---|---|
| R1 | 3 repetições por linha | p95 ≈ máximo; sem intervalo de confiança | Mais repetições quando o benchmark rodar no workflow opcional |
| R2 | Benchmark leva ~5 h | Não cabe no CI padrão | Fica sob demanda / workflow manual; reduzir limites numa versão "rápida" |
| R3 | ~~Gerador cria instâncias impossíveis~~ **Superado:** era o modelo; cenário `JANELAS_VIAVEIS` com certificado criado em 2026-12-15 | — | Feito |
| R4 | RSS na JVM compartilhada não mede nativo | Coluna RSS do benchmark principal ≈ 0 | Usar `OrToolsMemoryProbe` (JVM nova) como fonte oficial |
| R5 | Sem tráfego | Durações são de fluxo livre do perfil carro | Depende de fornecedor de tráfego (fora do MVP) |
| R6 | Moto roteada como carro | Distâncias/tempos de moto ficam pessimistas | Mantido; sem fonte de dados adequada (decisão da Fase 0) |
| R7 | Dados sintéticos e pontos aleatórios em SP | Não são listas reais de entregadores | Validar com listas reais anonimizadas no beta |

## Apêndice — tabela completa

Copiada sem edição de `target/optimization-benchmark.md`:

| Fonte | Cenário | Objetivo | Paradas | Escolhida | Qualidade | Distância (km) | Duração total (min) | Desloc. (min) | Atend. (min) | Espera (min) | Atraso pref. (min) | Viol. obrig./pref. | Ganho × original | Ganho × vizinho | Solver mediana (ms) | Solver p95 (ms) | Heap pico Δ (MB) | RSS pico Δ (MB) | Nativo ≈ (MB) |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| sintética | CONCENTRADO | DURATION | 10 | OR_TOOLS | FEASIBLE_APPROXIMATE | 7.9 | 40.6 | 13.6 | 27.0 | 0.0 | 0.0 | 0 / 0 | 40.9% | 3.2% | 2000 | 2047 | 2 | 0 | 0 |
| sintética | DISPERSO | DURATION | 10 | OR_TOOLS | FEASIBLE_APPROXIMATE | 122.1 | 226.0 | 198.6 | 27.5 | 0.0 | 0.0 | 0 / 0 | 56.5% | 10.8% | 2000 | 2000 | 2 | 0 | 0 |
| sintética | DISPERSO | DISTANCE | 10 | OR_TOOLS | FEASIBLE_APPROXIMATE | 106.2 | 267.3 | 239.8 | 27.5 | 0.0 | 0.0 | 0 / 0 | 50.7% | 12.3% | 2000 | 2000 | 2 | 0 | 0 |
| sintética | JANELAS_CONFLITANTES | DURATION | 10 | OR_TOOLS | FEASIBLE_APPROXIMATE | 112.2 | 240.9 | 208.4 | 32.5 | 0.0 | 7.2 | 0 / 1 | 93.9% | 67.9% | 2000 | 2000 | 2 | 0 | 0 |
| sintética | INALCANCAVEIS | DISTANCE | 10 | OR_TOOLS | FEASIBLE_APPROXIMATE | 96.9 | 203.0 | 173.1 | 29.9 | 0.0 | 0.0 | 0 / 0 | — | 9.6% | 2000 | 2000 | 2 | 0 | 0 |
| OSRM | CONCENTRADO | DURATION | 10 | OR_TOOLS | FEASIBLE_APPROXIMATE | 13.7 | 52.8 | 29.6 | 23.2 | 0.0 | 0.0 | 0 / 0 | 36.2% | 10.8% | 2000 | 2000 | 0 | 0 | 0 |
| OSRM | DISPERSO | DURATION | 10 | OR_TOOLS | FEASIBLE_APPROXIMATE | 133.6 | 218.0 | 186.1 | 31.9 | 0.0 | 0.0 | 0 / 0 | 25.2% | 1.1% | 2000 | 2000 | 0 | 0 | 0 |
| OSRM | DISPERSO | DISTANCE | 10 | OR_TOOLS | FEASIBLE_APPROXIMATE | 133.6 | 218.0 | 186.1 | 31.9 | 0.0 | 0.0 | 0 / 0 | 28.5% | 0.7% | 2000 | 2000 | 0 | 0 | 0 |
| OSRM | JANELAS_CONFLITANTES | DURATION | 10 | OR_TOOLS | FEASIBLE_APPROXIMATE | 145.5 | 247.4 | 215.4 | 32.0 | 0.0 | 0.0 | 0 / 0 | 92.5% | 80.9% | 2000 | 2000 | 0 | 0 | 0 |
| sintética | CONCENTRADO | DURATION | 20 | OR_TOOLS | FEASIBLE_APPROXIMATE | 11.0 | 82.7 | 19.0 | 63.6 | 0.0 | 0.0 | 0 / 0 | 32.6% | 3.3% | 2000 | 2000 | 0 | 0 | 0 |
| sintética | DISPERSO | DURATION | 20 | OR_TOOLS | FEASIBLE_APPROXIMATE | 118.3 | 256.0 | 196.0 | 60.0 | 0.0 | 0.0 | 0 / 0 | 64.3% | 17.7% | 2000 | 2000 | 2 | 0 | 0 |
| sintética | DISPERSO | DISTANCE | 20 | OR_TOOLS | FEASIBLE_APPROXIMATE | 98.4 | 296.1 | 236.1 | 60.0 | 0.0 | 0.0 | 0 / 0 | 62.3% | 23.6% | 2000 | 2000 | 2 | 0 | 0 |
| sintética | JANELAS_CONFLITANTES | DURATION | 20 | OR_TOOLS | FEASIBLE_APPROXIMATE | 138.2 | 306.7 | 238.9 | 67.8 | 0.0 | 0.0 | 0 / 0 | — | 74.7% | 2000 | 2000 | 2 | 0 | 0 |
| sintética | INALCANCAVEIS | DISTANCE | 20 | OR_TOOLS | FEASIBLE_APPROXIMATE | 102.6 | 314.4 | 248.5 | 65.9 | 0.0 | 0.0 | 0 / 0 | 68.7% | 19.5% | 2000 | 2000 | 2 | 0 | 0 |
| OSRM | CONCENTRADO | DURATION | 20 | OR_TOOLS | FEASIBLE_APPROXIMATE | 25.7 | 108.8 | 48.9 | 59.9 | 0.0 | 0.0 | 0 / 0 | 39.6% | 9.5% | 2000 | 2000 | 0 | 0 | 0 |
| OSRM | DISPERSO | DURATION | 20 | OR_TOOLS | FEASIBLE_APPROXIMATE | 164.8 | 315.1 | 251.7 | 63.5 | 0.0 | 0.0 | 0 / 0 | 47.9% | 8.3% | 2000 | 2000 | 2 | 0 | 0 |
| OSRM | DISPERSO | DISTANCE | 20 | OR_TOOLS | FEASIBLE_APPROXIMATE | 159.1 | 325.4 | 261.9 | 63.5 | 0.0 | 0.0 | 0 / 0 | 59.8% | 7.3% | 2000 | 2000 | 0 | 0 | 0 |
| OSRM | JANELAS_CONFLITANTES | DURATION | 20 | OR_TOOLS | FEASIBLE_APPROXIMATE | 280.1 | 421.9 | 364.8 | 57.1 | 0.0 | 50.1 | 0 / 2 | 91.7% | 83.9% | 2000 | 2000 | 0 | 0 | 0 |
| sintética | CONCENTRADO | DURATION | 50 | OR_TOOLS | FEASIBLE_APPROXIMATE | 17.5 | 180.5 | 29.9 | 150.6 | 0.0 | 0.0 | 0 / 0 | 49.5% | 7.6% | 5000 | 5000 | 4 | 0 | 0 |
| sintética | DISPERSO | DURATION | 50 | OR_TOOLS | FEASIBLE_APPROXIMATE | 178.6 | 449.9 | 301.3 | 148.7 | 0.0 | 0.0 | 0 / 0 | 75.1% | 12.7% | 5000 | 5000 | 4 | 0 | 0 |
| sintética | DISPERSO | DISTANCE | 50 | OR_TOOLS | FEASIBLE_APPROXIMATE | 158.5 | 488.5 | 339.9 | 148.7 | 0.0 | 0.0 | 0 / 0 | 79.3% | 11.9% | 5000 | 5000 | 2 | 0 | 0 |
| sintética | JANELAS_CONFLITANTES | DURATION | 50 | OR_TOOLS | FEASIBLE_APPROXIMATE | 250.0 | 566.7 | 410.5 | 155.7 | 0.5 | 198.7 | 0 / 3 | — | 80.6% | 5000 | 5000 | 2 | 0 | 0 |
| sintética | INALCANCAVEIS | DISTANCE | 50 | OR_TOOLS | FEASIBLE_APPROXIMATE | 175.1 | 521.1 | 366.2 | 154.8 | 0.0 | 0.0 | 0 / 0 | — | 22.5% | 5000 | 5001 | 4 | 0 | 0 |
| OSRM | CONCENTRADO | DURATION | 50 | OR_TOOLS | FEASIBLE_APPROXIMATE | 37.4 | 254.3 | 88.9 | 165.4 | 0.0 | 0.0 | 0 / 0 | 40.2% | 6.2% | 5000 | 5000 | 4 | 0 | 0 |
| OSRM | DISPERSO | DURATION | 50 | OR_TOOLS | FEASIBLE_APPROXIMATE | 273.1 | 623.7 | 470.2 | 153.4 | 0.0 | 0.0 | 0 / 0 | 64.8% | 9.3% | 5000 | 5001 | 2 | 0 | 0 |
| OSRM | DISPERSO | DISTANCE | 50 | OR_TOOLS | FEASIBLE_APPROXIMATE | 271.6 | 631.8 | 478.4 | 153.4 | 0.0 | 0.0 | 0 / 0 | 76.7% | 19.4% | 5000 | 5000 | 4 | 0 | 0 |
| OSRM | JANELAS_CONFLITANTES | DURATION | 50 | OR_TOOLS | FEASIBLE_APPROXIMATE | 420.9 | 802.8 | 642.5 | 160.3 | 0.0 | 1118.1 | 0 / 12 | — | 68.9% | 5000 | 5001 | 4 | 0 | 0 |
| sintética | CONCENTRADO | DURATION | 100 | OR_TOOLS | FEASIBLE_APPROXIMATE | 25.9 | 322.4 | 43.8 | 278.7 | 0.0 | 0.0 | 0 / 0 | 46.7% | 3.7% | 10000 | 10001 | 6 | 0 | 0 |
| sintética | DISPERSO | DURATION | 100 | OR_TOOLS | FEASIBLE_APPROXIMATE | 251.6 | 752.1 | 423.7 | 328.5 | 0.0 | 0.0 | 0 / 0 | 78.6% | 12.3% | 10000 | 10001 | 6 | 0 | 0 |
| sintética | DISPERSO | DISTANCE | 100 | OR_TOOLS | FEASIBLE_APPROXIMATE | 220.5 | 788.5 | 460.1 | 328.5 | 0.0 | 0.0 | 0 / 0 | 84.5% | 16.7% | 10000 | 10000 | 6 | 0 | 0 |
| sintética | JANELAS_CONFLITANTES | DURATION | 100 | NEAREST_NEIGHBOR | INFEASIBLE | 332.6 | 884.7 | 574.5 | 297.9 | 12.2 | 7001.7 | 6 / 23 | — | — | 10001 | 10001 | 6 | 0 | 0 |
| sintética | INALCANCAVEIS | DISTANCE | 100 | OR_TOOLS | FEASIBLE_APPROXIMATE | 242.2 | 820.8 | 524.6 | 296.1 | 0.0 | 0.0 | 0 / 0 | — | 20.0% | 10000 | 10000 | 6 | 0 | 0 |
| OSRM | CONCENTRADO | DURATION | 100 | OR_TOOLS | FEASIBLE_APPROXIMATE | 65.9 | 451.0 | 152.0 | 299.0 | 0.0 | 0.0 | 0 / 0 | 48.1% | 5.2% | 10000 | 10000 | 6 | 0 | 0 |
| OSRM | DISPERSO | DURATION | 100 | OR_TOOLS | FEASIBLE_APPROXIMATE | 399.5 | 1005.7 | 713.3 | 292.4 | 0.0 | 0.0 | 0 / 0 | 67.7% | 8.0% | 9315 | 9999 | 6 | 0 | 0 |
| OSRM | DISPERSO | DISTANCE | 100 | OR_TOOLS | FEASIBLE_APPROXIMATE | 396.8 | 1008.2 | 715.8 | 292.4 | 0.0 | 0.0 | 0 / 0 | 81.0% | 12.2% | 5330 | 10001 | 2 | 0 | 0 |
| OSRM | JANELAS_CONFLITANTES | DURATION | 100 | NEAREST_NEIGHBOR | INFEASIBLE | 491.3 | 1095.0 | 783.5 | 311.5 | 0.0 | 9155.6 | 10 / 19 | — | — | 5015 | 10000 | 2 | 0 | 0 |
| sintética | CONCENTRADO | DURATION | 200 | OR_TOOLS | FEASIBLE_APPROXIMATE | 42.9 | 673.3 | 73.2 | 600.1 | 0.0 | 0.0 | 0 / 0 | 48.5% | 1.1% | 5120 | 13222 | 6 | 2 | 0 |
| sintética | DISPERSO | DURATION | 200 | OR_TOOLS | FEASIBLE_APPROXIMATE | 388.9 | 1225.9 | 652.8 | 573.1 | 0.0 | 0.0 | 0 / 0 | 83.9% | 9.3% | 7437 | 17587 | 8 | 0 | 0 |
| sintética | DISPERSO | DISTANCE | 200 | OR_TOOLS | FEASIBLE_APPROXIMATE | 326.3 | 1313.5 | 740.4 | 573.1 | 0.0 | 0.0 | 0 / 0 | 89.7% | 18.4% | 5299 | 7331 | 6 | 0 | 0 |
| sintética | JANELAS_CONFLITANTES | DURATION | 200 | NEAREST_NEIGHBOR | INFEASIBLE | 427.6 | 1464.7 | 771.3 | 604.1 | 89.2 | 28482.7 | 7 / 47 | — | — | 7399 | 19153 | 8 | 0 | 0 |
| sintética | INALCANCAVEIS | DISTANCE | 200 | OR_TOOLS | FEASIBLE_APPROXIMATE | 343.8 | 1408.5 | 812.8 | 595.7 | 0.0 | 0.0 | 0 / 0 | — | 20.1% | 9502 | 20001 | 8 | 0 | 0 |
| OSRM | CONCENTRADO | DURATION | 200 | OR_TOOLS | FEASIBLE_APPROXIMATE | 87.4 | 801.0 | 204.0 | 597.0 | 0.0 | 0.0 | 0 / 0 | 51.8% | 4.4% | 20000 | 20001 | 16 | 0 | 0 |
| OSRM | DISPERSO | DURATION | 200 | OR_TOOLS | FEASIBLE_APPROXIMATE | 635.9 | 1711.2 | 1114.8 | 596.4 | 0.0 | 0.0 | 0 / 0 | 71.9% | 5.7% | 4842 | 20002 | 4 | 0 | 0 |
| OSRM | DISPERSO | DISTANCE | 200 | OR_TOOLS | FEASIBLE_APPROXIMATE | 583.9 | 1679.4 | 1083.0 | 596.4 | 0.0 | 0.0 | 0 / 0 | 85.7% | 21.4% | 20000 | 20002 | 16 | 0 | 0 |
| OSRM | JANELAS_CONFLITANTES | DURATION | 200 | NEAREST_NEIGHBOR | INFEASIBLE | 732.3 | 1914.2 | 1242.4 | 593.0 | 78.8 | 34826.6 | 13 / 44 | — | — | 5662 | 20004 | 4 | 0 | 0 |
