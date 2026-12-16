# Última sessão — 2026-12-16 (Fase 2, ciclo 2.5.7: CTO REVIEW 006 — Final Backend Hardening)

_Contexto: [`PROJECT_CONTEXT.md`](PROJECT_CONTEXT.md) · Revisão da fase: [`PHASE2_REVIEW.md`](PHASE2_REVIEW.md) §7 ·
Handoff anterior: [ciclo 2.5](SESSION_2026-12-15_FASE2_CICLO2_5.md)._

# HANDOFF — CHATGPT CTO

**Projeto:** Delivery Intelligence (nome interno) · repositório `MaiconDouglas-dev/TryDrive`
**Fase atual:** 2 — Routing Engine, ciclo 2.5.7 (Final Backend Hardening)
**Branch:** `fix/backend-hardening`, a partir de `main` `2e94a30`. Commits locais, **sem push** (aguarda o PO).
**Objetivo da sessão:** estabilizar o backend antes da Fase 3: as Missões 1–7 da CTO REVIEW 006.

## 1. Problemas identificados e reproduzidos
| # | Problema | Como foi reproduzido |
|---|---|---|
| M1 (P0) | Mudar partida, destino ou `endMode` não mudava `route.revision`. Uma proposta calculada sobre o plano antigo continuava aplicável e o resultado de uma execução em curso não virava `STALE`. As respostas de planejamento devolviam a revisão antiga (7 com o banco em 8). | 3 testes novos em `OptimizationIT` falharam contra o código anterior. |
| M2 (P1) | Linha de importação ficava em `PENDING` para sempre depois de `maxAttempts` (a reivindicação filtra `geo_attempts < max` e nada mudava o estado). O app consultaria indefinidamente. | Leitura do código + teste antigo que fixava `PENDING`; os testes novos não compilavam contra a API anterior. |
| M2 | Resultado de uma tentativa antiga podia sobrescrever a atual. | Teste `resultOfAnOldClaimIsDiscarded`. |
| M3 (P1) | Chave da memória sem bairro e sem UF (sem CEP, só a cidade) e sem complemento. Ruas homônimas em bairros diferentes, cidades homônimas em UFs diferentes e entradas diferentes do mesmo imóvel colidiam e a memória era aplicada sozinha. O sufixo do número já era preservado. | Leitura da chave + `AddressMemoryKeyTest`. |
| M4 (P1) | Tentativa antiga da **mesma instância** (pedido recuperado e reivindicado de novo) conseguia gravar resultado e manter o pedido vivo com heartbeat: o fencing usava só o nome do worker, que é fixo por instância. | `oldAttemptOfTheSameInstanceIsFencedOut` falhou. |
| M4 | Cancelar durante o OR-Tools não parava a busca: consumia CPU até o limite (10 s com 60 paradas). | `cancellingDuringTheSolverStopsTheSearchEarly` falhou (16,9 s). |
| M4 | Teto global da fila furava com pedidos simultâneos de usuários diferentes: 8 de 8 aceitos com teto 2 (a contagem só era serializada por usuário). | `OptimizationQueueLimitIT` falhou 2 de 2 vezes. |
| M4 | `currentPosition` fora de faixa e `constraint` desconhecida nas aprovações davam **500**. | `invalidOptimizationInputsAreRejectedWith4xx` falhou com 500. |
| M4 | Idempotência após mudança da revisão: **não era problema**. A mesma chave devolve o pedido original, que fica `STALE`; nenhum segundo pedido é criado. | Teste novo passou já no código anterior; ficou como regressão. |
| M4 | Heartbeat, recuperação, expiração e descarte de resultado de outro worker já funcionavam (testes do ciclo 2.5). | — |

## 2. Correções implementadas
- **M1:** trigger `V12__route_plan_revision.sql` (BEFORE UPDATE em `route`) incrementa a revisão quando mudam partida, destino, `endMode`, veículo, data ou arquivamento; nome e rótulos não contam. As respostas de `replacePlan`, `commitImport`, `reorder` e `planStop` leem a revisão do banco após o flush (o campo JPA é só leitura).
- **M2:** estado `FAILED` (V13). O worker move para `FAILED` as linhas que esgotaram tentativas e não estão reivindicadas. `POST /imports/{id}/geocoding/retry` volta as linhas a `PENDING` com tentativas zeradas (lote de outro usuário ⇒ 404, lote confirmado ⇒ 409). O pino manual funciona a partir de `FAILED`. Fencing por `geo_claimed_at`: gravação, nova tentativa e memória só valem para a reivindicação atual e a mesma `inputKey`. Recuperação após falha de infraestrutura: a linha volta a `PENDING` até o limite e depois `FAILED`, sempre com saída para o usuário.
- **M3:** chave = logradouro + número com sufixo + bairro + cidade + UF + CEP; complemento guardado à parte (V14). Memória aplicada sozinha só com tudo igual e CEP presente; senão vira **sugestão**: linha `NEEDS_REVIEW` com o 1º candidato `USER_MEMORY` e os motivos `MEMORY_NEEDS_CONFIRMATION` + `NO_POSTAL_CODE`/`COMPLEMENT_DIFFERS`. Continua privada por usuário.
- **M4:** heartbeat, término e nova tentativa exigem worker **e** número da tentativa (fencing token). O cancelamento vira um limite customizado do solver (`Solver.makeCustomLimit`, OR-Tools 9.15) que consulta o banco no máximo a cada 250 ms. O teto global da fila é checado sob advisory lock próprio (sempre depois do lock do usuário, para não haver deadlock). Validação ⇒ 400 para coordenadas fora de faixa e `constraint` que não existe ou não pede decisão.
- **M5:** `openapi.json` regenerado (27 caminhos) e `API_CONTRACTS.md` atualizado: `FAILED`, nova tentativa, sugestão de memória, revisão cobrindo o plano, novos 400/503, cancelamento no meio do OR-Tools e a lista do que falta para o offline/sincronização.

## 3. Arquivos modificados
- **Migrações novas:** `V12__route_plan_revision.sql`, `V13__geo_status_failed.sql`, `V14__address_memory_complement.sql` (nenhuma migração existente foi alterada).
- **addresses:** `ImportGeocoding`, `ImportController`, `ImportGeocodingService`, `AddressMemory`, `GeoStatus`, `ImportBatch`, `ImportLine`.
- **geocoding:** `ImportGeocodingWorker`.
- **routes:** `RouteService`, `RouteViews`, `RouteRepository`, `OptimizationRunStore`, `OptimizationService`, `OptimizationWorker`.
- **optimization:** `ConstraintConflict` (acessor `requiresDecision()`), `RouteOptimizer` e `OrToolsSolver` (sobrecarga com sinal de parada).
- **Testes:** `OptimizationIT`, `ImportGeocodingIT`, `ApiSecuritySweepIT`, `RouteOptimizerTest`; novos `AddressMemoryKeyTest` e `OptimizationQueueLimitIT`.
- **Docs:** `CLAUDE.md`, `API_CONTRACTS.md`, `openapi.json`, `ROADMAP.md`, `BACKLOG.md` (EPIC-R6), `PHASE2_REVIEW.md` (§7), `PROJECT_CONTEXT.md`, `CHANGELOG.md`, `END_TO_END_BENCHMARK.md` (regressão).

## 4. Decisões técnicas
- **Revisão do plano no banco (trigger), não no JPA:** mantém o mesmo mecanismo de V10 e cobre qualquer caminho de escrita. Nome e rótulos não invalidam propostas, porque não mudam a rota.
- **Fencing por número da tentativa** em vez de um token novo: `attempts` já é incrementado na reivindicação e é único por tentativa; não exigiu migração.
- **Cancelamento por limite customizado do OR-Tools:** a API Java 9.15 oferece `Solver.makeCustomLimit(BooleanSupplier)` (conferido no jar). O supplier é chamado com muita frequência (~770 mil vezes em 3 s), então ele só consulta o banco a cada 250 ms. Medido: não piora a solução (seção 6).
- **Teto global com advisory lock dedicado:** serializa só a criação de pedidos (operação curta), sem broker. O teto de execução simultânea já usava lock próprio.
- **Memórias antigas não são migradas:** sem bairro/UF/complemento gravados, não há como reconstruir a chave nova com segurança. Elas deixam de ser aplicadas sozinhas (o usuário regrava ao confirmar). Decisão conservadora; ver pendências.
- **Idempotência após mudança de revisão:** mantida como está (devolve o pedido original, que vira `STALE`). O app precisa de uma chave nova para pedir outra otimização depois de mudar a rota.

## 5. Testes adicionados
- `OptimizationIT` +7: plano muda ⇒ proposta inválida e revisão nova nas respostas; plano muda durante a execução ⇒ `STALE`; toda resposta de planejamento traz a revisão atual; fencing da tentativa antiga; cancelamento no meio do OR-Tools (< 5 s); entradas inválidas ⇒ 4xx (9 casos); mesma chave após mudança ⇒ pedido original `STALE`.
- `OptimizationQueueLimitIT` (novo): 8 usuários simultâneos com teto 2 ⇒ 2 aceitos, 6 recebem 503.
- `ImportGeocodingIT` +4: tentativas esgotadas ⇒ `FAILED` + nova tentativa + pino manual; linhas já além do limite ⇒ `FAILED`; resultado de reivindicação antiga descartado; memória ambígua só sugerida.
- `AddressMemoryKeyTest` (novo, 4): bairro, UF, sufixo e complemento separam as chaves.
- `ApiSecuritySweepIT`: novo endpoint classificado como `OWNED` e testado contra outro usuário.

## 6. Resultados consolidados dos testes
| O quê | Resultado | Situação |
|---|---|---|
| `./mvnw -B verify` completo | **287 unitários + 156 de integração, 0 falhas**, BUILD SUCCESS | executado |
| Testes do OSRM real (`OsrmContractIT`, `OSRM_URL=http://127.0.0.1:5000`) | 4/4 | executado à parte (pulados no `verify`) |
| Varredura cross-tenant (`ApiSecuritySweepIT`) | aprovada, incluindo o endpoint novo | executado |
| Concorrência (`OptimizationQueueLimitIT`, idempotência simultânea, corrida do limitador) | aprovados | executado |
| Benchmark ponta a ponta (CNEFE + OSRM real + OR-Tools, 10–200) | 1/1; nenhuma encomenda perdida; revisão manual igual ao 2.5; km +1,0% (100) e +0,5% (200) | executado (2ª rodada, com `caffeinate`) |
| Qualidade com e sem o limite de cancelamento (100 e 139 paradas, 3 rodadas) | mesma pontuação (uma rodada com 0,08% de diferença) | executado (teste temporário, removido) |
| Workflow `osrm-real` no GitHub | não executado | não verificado (consome minutos; sem autorização) |
| CI do branch | não executado | sem push |

**Ressalva de medição:** a 1ª rodada do benchmark mostrou a reotimização de 200 em 10,8 s em vez de ~20 s. Investiguei: com o Mac dormindo, o limite do OR-Tools (tempo de relógio) expira enquanto o benchmark (tempo monotônico) não conta o sono; o banco registrou 8,5 min de relógio para 10,5 s medidos. Com `caffeinate -i`, 20,0 s. Não é defeito do código. O tempo do caso de 10 endereços (16,6 s ponta a ponta) é a carga fria da biblioteca nativa (13,4 s; 4,3 s na rodada anterior do mesmo dia).

## 7. Problemas ainda pendentes
- **Licença comercial do CNEFE** não confirmada (bloqueia produção).
- **Memórias gravadas antes do 2.5.7** não são mais aplicadas sozinhas. Em desenvolvimento não há dados reais; antes do beta, decidir se basta (proposta: sim).
- **Offline e sincronização** não implementados (`/sync`, cursor de mudanças, conflitos): Fase 3.
- Comparação com geocodificadores externos e provedor de tiles: exigem contas (autorização).

## 8. Limitações e riscos restantes
- O cancelamento interrompe o OR-Tools, mas não uma chamada ao OSRM (matriz ou geometria) já em curso; ela termina e o resultado é descartado.
- O limite de tempo do OR-Tools conta tempo de relógio: em servidor isso não importa, mas benchmarks locais precisam de `caffeinate`.
- O advisory lock da fila serializa a criação de pedidos entre todos os usuários. Barato hoje (operação de milissegundos); reavaliar acima de milhares de pedidos por minuto.
- A primeira otimização após subir a JVM paga a carga da biblioteca nativa (4–14 s medidos). Proposta para a Fase 3/beta: aquecer na inicialização.
- Cobertura geográfica continua só São Paulo + Campinas.

## 9. Prontidão para a Fase 3 — ciclo 3.1
O backend está pronto para o ciclo 3.1 (estrutura Flutter, autenticação, dashboard), na minha avaliação: os contratos usados pelo app (auth/refresh, importação, revisão geográfica, candidatos, pino manual, otimização assíncrona, cancelamento, aplicação, eventos de entrega, reotimização, versões) estão implementados, testados e documentados em `API_CONTRACTS.md` e `openapi.json`. O offline completo depende de `/sync`, que está documentado como não implementado e deve entrar na Fase 3. A decisão de abrir a Fase 3 é do CTO e do PO.

## 10. Commits realizados (branch `fix/backend-hardening`, sem push)
| Commit | Conteúdo |
|---|---|
| `f79c26c` | docs(claude): regras de eficiência da CTO REVIEW 006 que faltavam no `CLAUDE.md` |
| `fc91086` | fix(routes): revisão da rota inclui o plano e as respostas trazem a revisão atual (M1) |
| `b799faa` | fix(geocoding): estado `FAILED`, nova tentativa e fencing das tentativas antigas (M2) |
| `77001fc` | fix(addresses): chave da memória sem colisões e memória ambígua só sugerida (M3) |
| `020ced8` | fix(optimization): fencing por tentativa, cancelamento interrompe o OR-Tools e teto global sob concorrência (M4) |
| `f4f4534` | docs(api): contratos do ciclo 2.5.7 e OpenAPI regenerado (M5) |
| (este) | docs: handoff, revisão da Fase 2 e documentos de status do ciclo 2.5.7 (M7) |

**MCPs usados:** Context7 (OR-Tools: interrupção da busca por callback/limite). Nenhum serviço externo, download ou deploy.

## 11. Próxima ação necessária
1. **PO:** autorizar o push do branch `fix/backend-hardening` e o merge na `main` (depois do CI verde, apagar o branch).
2. **CTO:** revisar o ciclo 2.5.7 e decidir o encerramento da Fase 2.
3. **PO/CTO:** aprovar o início da Fase 3 (ciclo 3.1), que não foi iniciado.
