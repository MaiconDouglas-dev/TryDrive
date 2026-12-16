# Benchmark ponta a ponta — Fase 2 (ciclo 2.5.6)

_2026-12-15 · CTO REVIEW 005, Missão 10. **Medido, não estimado.** MacBook Apple M5 (arm64, 10 CPUs, 16 GB; Docker
8 GB), Java 21, PostgreSQL 18 + PostGIS de desenvolvimento com o CNEFE de São Paulo + Campinas carregado, OSRM v26.11.0
(recorte SP + Campinas) e OR-Tools 9.15._

## O que foi exercitado
Pela API, para 10, 20, 50, 100 e 200 endereços:
importação → geocodificação (worker) → revisão → agrupamento → commit → otimização (fila → matriz OSRM → OR-Tools +
baselines → validador → geometria OSRM) → aplicação da versão → **execução** (~30% das paradas concluídas com eventos
reais) → **reotimização** a partir da posição da última entrega (histórico real, destino original) → aplicação.

Endereços: **números reais da base pública do CNEFE** num raio de 2,5 km em Pinheiros (São Paulo), sorteados por semente
fixa — nenhum dado de destinatário. Ruído controlado em cada lote: 1 a cada 20 com erro de digitação, 1 a cada 25 com
número inexistente, 1 encomenda extra no mesmo imóvel da primeira linha e 1 linha fora da cobertura (Curitiba).
Revisão "do usuário" simulada de forma determinística e contada como manual: escolhe o 1º candidato; ignora não
encontrados e fora da cobertura; confirma grupos. Usuário de teste com plano PRO concedido por SQL (100/200 paradas) —
o FREE não foi alterado.

```bash
docker compose up -d postgres && docker compose --profile routing up -d osrm
cd services/backend && ./mvnw test -Dtest=EndToEndBenchmark -De2e=true
```

## Resultados

| Endereços | Linhas | Localizadas automático | Revisão manual | Ignoradas | Paradas | Encomendas (entrada → na rota) | Importar (ms) | Geocodificar (ms) | Revisar (ms) | Commit (ms) | Fila (ms) | Matriz OSRM (ms) | OR-Tools (ms) | Geometria (ms) | Otimização total (ms) | Aplicar (ms) | Reotimização total (ms) | Ponta a ponta (ms) | Qualidade | Estratégia | km | h | Economia km × ordem da lista | Economia tempo × lista | Reotim. | Concluídas antes | RSS (MB) | CPU (s) |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 10 | 12 | 11 | 0 | 1 | 10 | 11 → 11 | 51 | 350 | 25 | 54 | 6 | 61 | 5254 | 50 | 5422 | 18 | 2070 | 8315 | FEASIBLE_APPROXIMATE | OR_TOOLS | 19.1 | 0.96 | 40.7% | 28.9% | FEASIBLE_APPROXIMATE | 3 | 496 | 5.7 |
| 20 | 22 | 19 | 2 | 1 | 20 | 21 → 21 | 18 | 438 | 40 | 31 | 2 | 45 | 2001 | 26 | 2098 | 19 | 2092 | 4912 | FEASIBLE_APPROXIMATE | OR_TOOLS | 31.7 | 1.69 | 49.8% | 35.7% | FEASIBLE_APPROXIMATE | 6 | 507 | 4.9 |
| 50 | 52 | 47 | 4 | 1 | 50 | 51 → 51 | 26 | 855 | 49 | 51 | 2 | 113 | 5001 | 28 | 5171 | 31 | 5137 | 11567 | FEASIBLE_APPROXIMATE | OR_TOOLS | 48.0 | 3.39 | 69.0% | 48.8% | FEASIBLE_APPROXIMATE | 15 | 518 | 11.8 |
| 100 | 102 | 93 | 7 | 2 | 99 | 100 → 100 | 38 | 1453 | 104 | 85 | 2 | 242 | 10003 | 21 | 10292 | 50 | 10243 | 22590 | FEASIBLE_APPROXIMATE | OR_TOOLS | 73.3 | 5.96 | 75.7% | 53.8% | FEASIBLE_APPROXIMATE | 29 | 528 | 22.3 |
| 200 | 202 | 188 | 11 | 3 | 198 | 199 → 199 | 62 | 3085 | 216 | 158 | 2 | 569 | 20005 | 30 | 20635 | 84 | 20508 | 45229 | FEASIBLE_APPROXIMATE | OR_TOOLS | 105.0 | 10.59 | 83.0% | 59.5% | FEASIBLE_APPROXIMATE | 59 | 533 | 43.2 |

## Leitura
- **Fluxo completo funcionou em todos os tamanhos**; nenhuma encomenda perdida: encomendas que entraram (linhas não
  ignoradas) = encomendas na rota, inclusive depois da reotimização.
- **Revisão manual:** 0 a 11 linhas por lote (0–5,5%) além das ignoradas (1–3: a linha fora da cobertura + não
  encontradas). O ruído injetado (digitação e número inexistente) foi parar em revisão, como esperado.
- **Agrupamento:** a encomenda extra no mesmo imóvel virou a mesma parada (`GEO_CONFIRMED`) — paradas = encomendas − 1
  em todos os tamanhos.
- **Tempo:** dominado pelo limite de tempo do OR-Tools (2/5/10/20 s). Com 200 endereços, ponta a ponta de **45 s**
  (geocodificação 3,1 s; matriz OSRM 0,6 s; OR-Tools 20 s; reotimização 20,5 s). A primeira linha (10) inclui a carga
  da biblioteca nativa do OR-Tools (5,3 s em vez de 2 s).
- **Economia contra a ordem da lista** (ordem sorteada: referência fraca) de 41–83% em km. **Não é economia de campo**:
  a lista colada pelo entregador não é aleatória. A comparação justa (contra vizinho mais próximo) está nas `baselines`
  de cada proposta e no `OPTIMIZATION_BENCHMARK.md`.
- **Memória do processo:** RSS ~500–533 MB com o contexto Spring completo; CPU do processo ≈ limite do OR-Tools ×
  2 (otimização + reotimização) + geocodificação.
- Todas as soluções `FEASIBLE_APPROXIMATE` (nenhuma declarada ótima).

## Cenários de robustez (CI, com motor viário dublê — `OptimizationIT`, `ImportGeocodingIT`)
Endereços ambíguos, incorretos, encomendas repetidas, agrupamentos indevidos, paradas travadas, janelas obrigatórias,
entregas concluídas, correções manuais, fora da cobertura, falha do OSRM (nova tentativa → FAILED), cancelamento
durante a otimização, rota alterada durante o processamento (STALE), worker reiniciado (recuperação), pedidos e workers
simultâneos e acesso por outros usuários — todos com teste automatizado (ver handoff).

## Limitações
- Uma área urbana só (Pinheiros); periferia e Campinas não entraram no ponta a ponta (entraram no benchmark de
  geocodificação).
- Revisão humana simulada (escolhe o 1º candidato); tempo humano de revisão não medido.
- Sem trânsito real; duração de atendimento = padrão do perfil.
- Execução em uma instância; concorrência entre instâncias coberta por teste, não por carga.

## Nova amostra independente de geocodificação (não usada em calibração)
12.648 estabelecimentos comerciais com endereço no OpenStreetMap (lojas, farmácias, bancos, restaurantes…), distintos
dos 2.516 locais públicos usados na calibração do ciclo 2.4. Discordância = distância ao ponto OSM (o OSM também erra).

| Recorte | Locais | Encontrados | MATCHED | NEEDS_REVIEW | AMBIGUOUS | NOT_FOUND | Número exato | Precisão de imóvel | Mediana (m) | p95 (m) | Mediana só imóvel (m) | p95 só imóvel (m) | > 150 m (todos) | MATCHED a > 150 m | Latência mediana (ms) | Latência p95 (ms) |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| São Paulo — centro expandido (< 8 km da Sé) | 8964 | 99.2% | 54.6% | 42.3% | 2.4% | 0.8% | 79.1% | 77.0% | 19 | 132 | 18 | 98 | 4.5% | 2.1% | 7.9 | 14.2 |
| São Paulo — periferia (≥ 8 km da Sé) | 2875 | 98.7% | 47.5% | 46.3% | 4.9% | 1.3% | 76.0% | 75.4% | 19 | 237 | 17 | 102 | 7.4% | 1.5% | 7.8 | 13.9 |
| Campinas | 809 | 97.3% | 71.8% | 23.7% | 1.7% | 2.7% | 83.4% | 83.3% | 17 | 103 | 16 | 41 | 3.6% | 1.0% | 7.5 | 14.5 |
| Todos — desenvolvimento (linhas pares) | 6324 | 98.9% | 53.9% | 42.1% | 3.0% | 1.1% | 78.4% | 76.8% | 19 | 154 | 17 | 102 | 5.1% | 2.1% | 7.8 | 14.2 |
| Todos — avaliação (linhas ímpares) | 6324 | 99.1% | 54.3% | 41.9% | 2.9% | 0.9% | 79.0% | 77.3% | 19 | 154 | 17 | 88 | 5.1% | 1.7% | 7.9 | 14.2 |
| Todos | 12648 | 99.0% | 54.1% | 42.0% | 2.9% | 1.0% | 78.7% | 77.1% | 19 | 154 | 17 | 95 | 5.1% | 1.9% | 7.8 | 14.2 |

Precisão do melhor candidato (todos): {ROOFTOP=9725, ROOFTOP_ESTIMATED=21, STREET_SEGMENT=2776}. Fora da cobertura: 0.

**Leitura:** 99% encontrados; nos pontos de imóvel, discordância mediana de **17 m** e p95 de ~95 m; só **1,9%** dos
`MATCHED` a mais de 150 m. Mas **42% caem em revisão** (endereços comerciais têm muito sufixo de número, CEP próprio de
grande usuário e número fora da base) — custo de usabilidade a acompanhar no beta.

## Regressão do ciclo 2.5.7 (2026-12-16)
Mesmo comando, mesmos dados, depois das correções da CTO REVIEW 006. Rodado com `caffeinate -i` (ver a ressalva).

| Endereços | Revisão manual | Encomendas | km (2.5 → 2.5.7) | Ponta a ponta ms (2.5 → 2.5.7) |
|---|---|---|---|---|
| 10 | 0 → 0 | 11 → 11 | 19,1 → 19,1 | 8.315 → 16.622 (carga fria da biblioteca nativa: 13,4 s; na rodada anterior do mesmo dia, 4,3 s) |
| 20 | 2 → 2 | 21 → 21 | 31,7 → 31,7 | 4.912 → 4.946 |
| 50 | 4 → 4 | 51 → 51 | 48,0 → 48,0 | 11.567 → 11.731 |
| 100 | 7 → 7 | 100 → 100 | 73,3 → 74,0 | 22.590 → 23.292 |
| 200 | 11 → 11 | 199 → 199 | 105,0 → 105,5 | 45.229 → 46.002 |

- Nenhuma encomenda perdida; revisão manual idêntica.
- km +1,0% (100) e +0,5% (200): variação normal do OR-Tools com limite de tempo. Medido à parte (100 e 139 paradas,
  3 rodadas cada, com e sem o limite de cancelamento): mesma pontuação, exceto uma rodada com 0,08% de diferença. O
  limite de cancelamento não piora a solução.
- **Ressalva de medição:** a primeira rodada do dia (sem `caffeinate`) mostrou a reotimização de 200 em 10,8 s em vez de
  ~20 s. A causa foi o Mac dormindo: o limite do OR-Tools conta tempo de relógio (inclusive o sono) e o benchmark mede
  tempo monotônico. O banco registrou 8,5 min de relógio para 10,5 s medidos. Rodar benchmarks longos com
  `caffeinate -i`.

