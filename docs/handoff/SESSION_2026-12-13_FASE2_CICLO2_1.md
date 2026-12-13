# Última sessão — 2026-12-13 (Fase 2, ciclo 2.1: fundação do roteamento)

_Fase 1: [`PHASE1_REVIEW.md`](PHASE1_REVIEW.md). Handoff anterior: [Fase 1, ciclo 7](SESSION_2026-12-13_FASE1_CICLO7.md)._

## HANDOFF — CHATGPT CTO

**Projeto:** Delivery Intelligence (nome interno provisório). Repositório privado `MaiconDouglas-dev/TryDrive`.

**Fase atual:** Fase 2 — Routing Engine, **aprovada pelo PO em 2026-12-13**. Ciclo 2.1 (US-601 parcial, US-603)
concluído localmente no branch `feat/routing-foundation`. Plano de ciclos 2.1–2.5 em `docs/ROADMAP.md`.

**Objetivo da sessão:** criar a base do motor de rotas sem depender de downloads: porta e adapter de matriz viária,
modelo do problema, validador independente e as estratégias de referência contra as quais o OR-Tools será medido.

**Levantamento antes de codar (fatos medidos, sem download):**
- Docker Desktop com **8 GB de RAM** e 10 CPUs; 550 GB livres em disco.
- Imagem `ghcr.io/project-osrm/osrm-backend:v26.11.0-debian`: multi-arquitetura com arm64 nativo, **~129 MB**.
- Extratos Geofabrik (12/12/2026): Sudeste **866 MB**, Sul 436 MB, Nordeste 447 MB, Centro-Oeste 210 MB, Norte 162 MB,
  Brasil 2,1 GB. Brasil inteiro está fora de questão com 8 GB no Docker; o Sudeste é o candidato, com risco de RAM.

**Implementação realizada:**
- **Módulo `routing`** (API pública): `Coordinate` (não aparece em log), `TravelMatrix` (assimétrica, `UNREACHABLE`
  explícito, rótulo de provedor e de "sem trânsito real"), `DistanceMatrixPort`, `RoutingUnavailableException`.
- **Adapter OSRM `/table`** (`routing/osrm`): `longitude,latitude`, `annotations=duration,distance`, **sem
  `fallback_speed`** (que estimaria em linha reta), `null` ⇒ inalcançável, arredondamento para metros/segundos,
  timeouts de conexão e leitura, limite de pontos antes de chamar o motor (≤ `--max-table-size` do servidor), erros
  com o código do OSRM (`TooBig`, `NoTable`…) sem repassar mensagem. Log só com número de pontos e tempo.
- **Módulo `optimization`:** `OptimizationProblem` (1 veículo; índice 0 = partida; travas; paradas visitadas;
  janelas; término `RETURN_TO_START`/`FIXED_END`/`OPEN`), `RouteValidator` **independente** (cobertura, duplicatas,
  ids desconhecidos, travas, visitadas fora do lugar, trechos sem caminho, janelas perdidas; espera em janela
  antecipada; totais só pela matriz, trecho impossível não é somado nem estimado), `SequenceStrategy` e as baselines
  `ORIGINAL_ORDER` e `NEAREST_NEIGHBOR` (pela matriz viária, respeitando travas e visitadas, determinística).

**Arquivos criados:** `routing/{package-info, Coordinate, TravelMatrix, DistanceMatrixPort,
RoutingUnavailableException}`, `routing/osrm/{OsrmProperties, OsrmDistanceMatrixAdapter}`;
`optimization/{package-info, Objective, EndMode, Visit, OptimizationProblem, RouteEvaluation, RouteValidator,
SequenceStrategy}`, `optimization/strategy/{OriginalOrderStrategy, NearestNeighborStrategy}`; testes
`routing/osrm/OsrmDistanceMatrixAdapterTest`, `optimization/{SyntheticMatrix, RouteValidatorTest}`,
`optimization/strategy/NearestNeighborStrategyTest`.

**Arquivos modificados:** `docs/ROADMAP.md` (ciclos da Fase 2), `docs/BACKLOG.md`, `docs/architecture/ARCHITECTURE.md`,
`README.md`, `CHANGELOG.md`, `CLAUDE.md`.

**Decisões técnicas:**
1. **`optimization` recebe a matriz pronta** e não conhece o OSRM: cálculo viário e otimização separados (ADR-0004).
2. **Inalcançável é estado, não número:** o validador marca `UNREACHABLE_LEG` e a rota fica inviável — nunca é
   preenchida com estimativa nem marcada como boa.
3. **Nenhuma estratégia se autoavalia:** toda sequência passa pelo validador, que recalcula os totais.
4. **Matrizes sintéticas só em teste**, rotuladas como sintéticas (`provider = "synthetic"`), nunca como distância real.
5. **URI montada à mão** para o OSRM: o template do Spring codificaria `;` e `,` das coordenadas.

**Alternativas consideradas:** WireMock para o teste do adapter (usei o servidor HTTP do próprio JDK, sem nova
dependência); `fallback_speed` do OSRM para não deixar buracos (rejeitado: linha reta como métrica); 2-opt já como
baseline (adiado: a ADR-0005 pede ordem original e vizinho mais próximo; 2-opt pode virar estratégia extra no 2.3).

**MCPs utilizados:** Context7 — OSRM (`/table`: formato, `null`, códigos de erro, `fallback_speed`). Registro
`ghcr.io` e Geofabrik consultados só por cabeçalho (tamanhos e tags), sem baixar arquivos.

**Engenharia reversa:** não aplicada.

**Testes executados:** `./mvnw -B verify` → **BUILD SUCCESS**, 216 unitários + 76 de integração, 0 falhas.
- Adapter OSRM (7): matriz assimétrica com arredondamento e inalcançável; URL em `lon,lat` sem `fallback`; erro do
  OSRM com código; `code` diferente de `Ok`; matriz malformada; motor fora do ar e lento ⇒ indisponível; limites de
  pontos antes da chamada; coordenada fora do `toString`.
- Validador (6): totais por modo de término e assimetria; cobertura/duplicata/desconhecida; trecho impossível;
  travas e visitadas; janelas (espera e perda); entrada inconsistente.
- Vizinho mais próximo (10): escolha pela matriz; objetivo duração ≠ distância; pula inalcançáveis; 10/20/50/100/200
  paradas com travas e visitadas; **propriedade em 1.000 instâncias × 2 objetivos** (US-603); ordem original.

**Estado atual:** base do motor pronta e testada; **nenhum motor real rodando ainda**. Nada commitado no branch
`feat/routing-foundation`.

**Problemas encontrados / riscos:**
- **RAM:** pré-processar o Sudeste (866 MB) pode passar dos 8 GB do Docker. Plano: medir; se estourar, aumentar a
  memória do Docker (ação do PO no Docker Desktop) ou recortar a área (ex.: região de Campinas/SP).
- O `osrm-routed` precisa subir com `--max-table-size` ≥ 250 (padrão 100) para 200 paradas.
- Paradas ainda não têm coordenadas (geocodificação é o ciclo 2.4); benchmarks do 2.3 usam coordenadas sintéticas
  sobre o mapa real.

**Decisões pendentes:**
1. **Autorizar os downloads do ciclo 2.2** (ver abaixo).
2. Pendentes da Fase 1 (`PHASE1_REVIEW.md`): provedor de e-mail, valores dos planos, atalho de entrega, retenção.

**Próxima etapa sugerida:** Ciclo 2.2 — OSRM real. Downloads necessários:
| Arquivo | Origem | Tamanho | Licença |
|---|---|---|---|
| Imagem `osrm-backend:v26.11.0-debian` (arm64) | ghcr.io/project-osrm | ~129 MB | BSD-2 |
| `sudeste-latest.osm.pbf` | download.geofabrik.de | ~866 MB | ODbL (atribuição) |
Os dados ficam fora do git (`infrastructure/routing/data/`, ignorado). Pré-processamento MLD medido com tempo, RAM e
disco; servidor em Docker Compose (perfil `routing`); teste de contrato com o motor real.

**Contexto técnico para revisão:** `routing/osrm/OsrmDistanceMatrixAdapter.java`; `optimization/RouteValidator.java`;
`optimization/strategy/NearestNeighborStrategy.java`; `optimization/strategy/NearestNeighborStrategyTest.java`.
