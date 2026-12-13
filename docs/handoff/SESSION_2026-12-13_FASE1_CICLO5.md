# Última sessão — 2026-12-13 (Fase 1, ciclo 5: rotas, paradas e execução)

_Handoffs anteriores: [ciclo 4](SESSION_2026-12-12_FASE1_CICLO4.md) · [ciclo 3](SESSION_2026-12-12_FASE1_CICLO3.md) · [ciclo 2](SESSION_2026-12-12_FASE1_CICLO2.md) · [ciclo 1](SESSION_2026-12-12_FASE1_CICLO1.md) · [Fase 0](SESSION_2026-12-12_FASE0.md)._

## HANDOFF — CHATGPT CTO

**Projeto:** Delivery Intelligence (nome interno provisório). Repositório privado `MaiconDouglas-dev/TryDrive`.

**Fase atual:** Fase 1 — Core Backend. Ciclo 5 (US-404 final, US-501 a US-504) concluído localmente no branch
`feat/routes`. Ciclos 1–4 na `main` com CI verde.

**Objetivo da sessão:** fechar o fluxo do dia do entregador no backend: criar a rota, transformar a lista revisada
em paradas e encomendas, ordenar manualmente com histórico de versões, planejar cada parada e executar as entregas
com estados validados e à prova de reenvio offline.

**Implementação realizada:**
- **Módulo `routes`** (agregado `Route` → `Stop` → `Parcel`):
  - Rota com data, nome (padrão "Rota dd/MM/aaaa"), veículo (verificado via `vehicles.VehicleDirectory`), início,
    modo de término (`RETURN_TO_START`, `FIXED_END`, `OPEN`) e fim. Status e progresso **derivados** das encomendas;
    `nextStopId` = primeira parada não visitada da sequência. Arquivar esconde a rota e suas encomendas.
  - **Commit da importação** via `addresses.ImportCommits` (mesma transação: se falhar, o lote não fica marcado).
    Mesma chave de parada junta encomendas, inclusive com paradas que já estavam na rota; novas paradas entram no fim.
    Informa encomendas cujo id já estava na rota. Lote usado fica somente leitura.
  - **Versões imutáveis** da sequência (`route_version` + `route_version_stop`): `IMPORT` e `MANUAL`, qualidade
    `MANUAL` (nunca `OPTIMAL` sem otimizador). Ordem manual exige permutação exata, respeita paradas travadas e não
    move paradas já visitadas. Sem mudança, nenhuma versão é criada.
  - **Planejamento por parada:** prioridade (`NORMAL`/`HIGH`/`URGENT`), trava, janela de horário, tempo de
    atendimento (padrão do perfil quando nulo), observações.
  - **Execução:** `POST /parcels/{id}/transitions` aplica a tabela do PRD §4; motivo obrigatório para `FAILED`;
    evento append-only com horário do dispositivo e do servidor e localização opcional; `Idempotency-Key` devolve o
    resultado original quando a ação é reenviada.
- **APIs públicas entre módulos:** `vehicles.VehicleDirectory` e `addresses.ImportCommits` — `routes` não toca em
  nada interno dos outros módulos (verificado pelo `ModularityTests`).
- **Migração V5:** `route`, `stop`, `parcel`, `route_version`, `route_version_stop`, `delivery_event` e colunas de
  commit em `import_batch`, com CHECKs (FIXED_END exige fim; FAILED exige motivo; janela início < fim), FK diferida da
  versão atual e índices únicos parciais (chave de parada e posição travada por rota; chave de idempotência por usuário).

**Arquivos criados:**
- `db/migration/V5__routes_stops_parcels.sql`
- `routes/{package-info}`, `routes/domain/{Route, Stop, Parcel, ParcelStatus, FailureReason, EndMode, GeoPoint,
  StopAddress, StopPriority, RouteVersion, DeliveryEvent, InvalidTransitionException}`,
  `routes/application/{RouteService, ParcelService, RouteViews}`,
  `routes/infra/{RouteRepository, RouteVersionRepository, ParcelRepository, DeliveryEventRepository, RouteProperties}`,
  `routes/api/{RouteController, ParcelController}`
- `vehicles/VehicleDirectory`, `vehicles/application/VehicleDirectoryService`, `addresses/ImportCommits`,
  `addresses/application/ImportCommitsService`
- Testes: `routes/domain/{ParcelStatusTest, RouteTest, RouteFixtures}`, `routes/api/RouteIT`

**Arquivos modificados:** `addresses/domain/ImportBatch` (commit e bloqueio após uso), `addresses/api/ImportController`
(`committedRouteId`); docs: `API_CONTRACTS.md`, `DATA_MODEL.md`, `BACKLOG.md`, `CHANGELOG.md`, `README.md`, `CLAUDE.md`.

**Decisões técnicas (para revisão):**
1. **Trava = posição atual** (`locked: true`), em vez de número arbitrário: o app reordena e depois trava. Evita
   sequência que contradiz a própria trava.
2. **Parada visitada não muda de lugar** na ordem manual (mesma regra que a reotimização terá na Fase 2).
3. **Status de rota e parada derivados** das encomendas, não armazenados: nunca ficam inconsistentes.
4. **Coordenadas em lat/lng numérico**, sem `geography`/Hibernate Spatial ainda; entra quando houver consulta espacial.
5. **Parada guarda cópia do endereço**; a tabela `address` compartilhada entre rotas vem com geocodificação/memória.
6. **Transições estritas do PRD**: entregar exige passar por `EN_ROUTE` e `AT_STOP` (3 toques). Ver decisão pendente 1.
7. **Versão `IMPORT`** adicionada aos tipos do modelo de dados, para distinguir ordem de importação de ordem manual.

**Alternativas consideradas:** status da rota armazenado (rejeitado: duplica estado); trava por número livre
(rejeitado: estados contraditórios); Hibernate Spatial agora (adiado: dependência sem uso real ainda); idempotência
por tabela própria `sync_operation` (fica para o `/sync` da Fase 3; por ora a chave vive no evento).

**MCPs utilizados:** nenhum novo neste ciclo (sem API de biblioteca nova além de JPA/Spring Data já em uso).

**Engenharia reversa:** não aplicada.

**Testes executados:** `./mvnw -B verify` → **BUILD SUCCESS**, 178 unitários + 59 de integração, 0 falhas.
- `ParcelStatusTest` (98): as **49 combinações** origem × destino conferidas contra uma cópia independente da
  tabela do PRD, na tabela e na entidade (inválida ⇒ exceção e estado inalterado).
- `RouteTest` (8): agrupamento e junção com paradas existentes, limite antes de alterar, permutação/trava/visitada,
  status/progresso/próxima parada, motivo obrigatório, validações de plano e de parada.
- `RouteIT` (11): criação com padrões; veículo de outro usuário ⇒ 400; commit cria **1 parada com 3 encomendas** e a
  versão 1; lote usado fica bloqueado; segunda importação junta e acrescenta; lote não revisado ⇒ 409; ordem manual cria
  versão 2 e respeita trava; ciclo de vida completo com evento e horário do dispositivo; transições inválidas ⇒ 409;
  **reenvio com a mesma chave não duplica** e chave reaproveitada ⇒ 409; rota arquivada some; **acesso cruzado ⇒ 404
  em todas as operações de rota, parada, versão, commit e encomenda**.
- Logs conferidos: só IDs e estados; nenhum endereço.

**Estado atual:** o backend cobre o fluxo completo sem mapa: cadastrar, colar lista, revisar, criar rota, ordenar,
executar entregas. Ainda sem geocodificação, otimização ou limites de plano. Nada commitado no branch `feat/routes`.

**Problemas encontrados / riscos:**
- Teto de paradas é técnico (500); o limite comercial (Free = 20) ainda não existe — ciclo 6.
- Listagem de rotas não traz status/progresso (evita N+1); o app precisa abrir a rota para ver.
- Corrida rara: duas requisições com a mesma `Idempotency-Key` em paralelo ⇒ uma recebe 409 (reenviar resolve).
- `delivery_event` guarda localização do entregador: dado pessoal do próprio usuário; entra na política de retenção.

**Decisões pendentes:**
1. **Atalho de entrega:** permitir `PENDING → DELIVERED` direto (1 toque) quando o entregador não marca o caminho?
   O PRD exige 3 passos; na prática pode irritar. Recomendo decidir com teste de campo.
2. Aprovar trava = posição atual (decisão 1) e versão `IMPORT` (decisão 7).
3. Pendentes anteriores: provedor de e-mail; retenção de lotes e eventos; exemplos reais de listas; PUT vs PATCH.

**Próxima etapa sugerida:** Ciclo 6 — planos e entitlements (US-901): `plan`, `plan_entitlement`, `subscription`
manual, `GET /me/entitlements`, e aplicar `route.max_stops` no commit da importação (Free = 20, sem cobrança). Depois,
ciclo 7: varredura de BOLA automatizada para todos os endpoints (US-1001) e mascaramento de PII em logs (US-1002),
fechando a Fase 1.

**Contexto técnico para revisão:** `routes/domain/Route.java` (commit, reordenação, status);
`routes/domain/ParcelStatus.java` (tabela de transições); `routes/application/ParcelService.java` (idempotência);
`db/migration/V5__routes_stops_parcels.sql`; `routes/api/RouteIT.java`.
