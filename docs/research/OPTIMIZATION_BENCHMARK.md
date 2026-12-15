# Benchmark de otimização — OR-Tools × baselines (ciclo 2.3)

> Medido em 2026-12-13/14, no MacBook Apple M5 (arm64, 10 CPUs, 16 GB), Java 21.0.12.1, OR-Tools 9.15.6755,
> OSRM v26.11.0 com o recorte SP + Campinas. **Nada aqui é estimado:** todos os números saíram das execuções
> descritas abaixo. Tabela bruta: `services/backend/target/optimization-benchmark.md` (não versionada).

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
3. **Janelas conflitantes com 100 e 200 paradas ficaram inviáveis em todas as estratégias.** Nem o OR-Tools achou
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
| R3 | Gerador de janelas conflitantes cria instâncias provavelmente impossíveis em 100–200 paradas | Não distingue "solver fraco" de "instância impossível" | Ciclo futuro: gerar instâncias com solução viável conhecida (construída antes das janelas) |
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
