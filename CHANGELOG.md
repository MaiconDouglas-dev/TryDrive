# Changelog

Formato baseado em [Keep a Changelog](https://keepachangelog.com/pt-BR/1.1.0/).
Versionamento semântico será adotado a partir da primeira release.

## [Unreleased]
### Fixed (textos de privacidade, 2026-12-23)
- Ajustes e Privacidade negavam o uso da câmera, existente desde o 3.2.2. Agora informam uso, leitura no aparelho e
  descarte da foto; teste compara os textos com as permissões declaradas no Android e no iOS.
### Changed (documentação, 2026-12-23)
- Histórico de alterações movido do README para `docs/history/`, um arquivo por mês; README reescrito e atualizado.
### Fixed (CTO REVIEW 012-R1, 2026-12-23)
- Etiqueta: documento, telefone, e-mail, nome e observação saem de qualquer ponto da linha; trecho não identificado
  (bairro ou nome) exige decisão antes de "Adicionar à lista".
- Correção de linha: só é dada como salva se o conteúdo do servidor for o dela. Conflito com outro aparelho mostra os
  dois valores e pede escolha; "Conferi as linhas" não o libera.
- Câmera: sair durante a foto cancela a leitura, libera a câmera sem depender de outro quadro e apaga a foto atrasada.
### Added (CTO REVIEW 012-R1)
- `ReadingOrder` (Kotlin e Swift) com testes próprios; JUnit só nos testes do Android.
### Fixed (revisão de código do 3.2.2, 2026-12-23)
- Leitura de etiqueta: o remetente não é mais sugerido quando o destinatário marcado não foi lido ou quando as colunas
  se misturam; "Rua 10, 250" e "Rodovia BR 101, 500" mantêm o número no nome da via; outro número de 8 dígitos não
  substitui o CEP; "A/C Fulano" e observações são descartados; bairro ambíguo fica vazio, com aviso.
- Lidos agora: endereço inteiro em uma linha, "Bairro: … Cidade: … UF: …" juntos, "Cidade UF" sem traço, CEP
  `01.310-100`, estado por extenso e "R FLORES, 123" sem ponto.
- O diálogo de permissão não faz a câmera ser pedida de novo; "Adicionar" bloqueado diz o que fazer.
- Ordenação das linhas por fileiras (Android: sem o comparador que podia lançar exceção; iOS: em pixels).
- Fotos de leituras interrompidas são apagadas também ao iniciar o app.
### Added (ciclo 3.2.2, CTO REVIEW 012 etapa B, 2026-12-18)
- "Ler etiqueta": câmera pedida só após o toque; OCR no aparelho por canal próprio (ML Kit embutido no Android, Vision
  `pt-BR` no iOS), linhas na ordem da direção do texto; foto apagada após a leitura e resíduos limpos ao abrir; parser
  de etiqueta (destinatário x remetente, S/N, complemento, bairro, município, UF, CEP) que nunca escolhe em silêncio e
  não inventa CEP; conferência com Adicionar à lista / Editar (formulário da 3.2.1) / Ler novamente.
- `integration_test`: medição do OCR real e da câmera real com etiquetas sintéticas
  (`docs/research/LABEL_OCR_BENCHMARK.md`).
### Changed (3.2.2)
- Manifesto Android remove `RECORD_AUDIO` e `READ/WRITE_EXTERNAL_STORAGE` herdadas do plugin de câmera.
### Fixed (casos de borda do 3.2.1, CTO REVIEW 012 etapa A, 2026-12-18)
- Correção de linha com resposta perdida ou conflito de versão não deixa mais confirmar a prévia antiga: a intenção
  fica guardada, o mesmo lote é consultado e reconciliado, e a pessoa confere de novo; consulta que falha oferece
  "Conferir de novo".
- Lote sem encomenda ativa: bloqueio `NO_ACTIVE_LINES` no servidor (commit 409 sem marcar o lote) e estado vazio no
  app, sem criar rota.
- Contagem de paradas usa `stats.stops` (inclui linhas sem grupo).
- Rota que some no commit (404) ou "rota nova" de outro dia: nenhum destino é marcado sozinho.
### Fixed (correções do ciclo 3.2.1, CTO REVIEW 011-R1, 2026-12-18)
- Criação de rota sem inferência: o app não procura mais "a rota nova" por diferença na lista do dia. Cada intenção de
  criar leva uma `Idempotency-Key`; com a resposta perdida, a nova tentativa devolve a mesma rota e nada é ligado por
  suposição (antes, uma rota criada em outro aparelho podia receber o lote).
- Destino da confirmação: estados distintos para lista carregando, com erro, vazia, rota escolhida, rota nova e
  repetição da mesma tentativa. Escolher "Nova rota" depois de uma rota criada começa outra intenção. Rota arquivada ou
  virada do dia pedem nova escolha, sem troca silenciosa.
- Sucesso limpa texto, lote, destino e tentativa no próprio controlador, por qualquer saída (seta, voltar nativo, botão,
  tela fora de foco). Só o resultado mínimo da mensagem fica.
- "Tentar localizar de novo": um pedido por vez, botão em andamento, resposta de outro lote ignorada.
### Added (CTO REVIEW 011-R1)
- `POST /routes` aceita `Idempotency-Key` opcional (V18: `route.idempotency_key`, `request_fingerprint`, índice único
  por usuário). Mesma chave e mesmo pedido: a mesma rota; outro pedido: 409 `IDEMPOTENCY_KEY_REUSED`; rota da chave
  arquivada: 404. Sem chave, nada muda.
- `PUT /imports/{id}/lines/{lineNo}` aceita `text` (com `FIXED`): a linha é relida pelo mesmo leitor da colagem, no
  mesmo lote. No app, tocar numa linha da conferência corrige ou tira a linha sem criar lote novo (US-1207, parcial).
### Added (ciclo 3.2.1 — Home e entrada de endereços, CTO REVIEW 011, 2026-12-18)
- Home do dia: rotas da data local (`GET /routes?from=&to=`) com estado e progresso reais; carregando, vazio
  ("Monte sua rota") e erro com nova tentativa; nenhuma rota criada ao abrir; menu "Adicionar parada" ancorado no
  botão (o foco volta a ele); escolha explícita do destino quando há várias rotas; virada do dia ao voltar ao app.
- Entrada de endereços: formulário no formato do parser do servidor (CEP sem autocompletar), colagem com uma linha
  por endereço e leitura da área de transferência só no toque, limites (50.000 caracteres, 500 linhas, 300 por linha),
  duplicidades sinalizadas, prévia local, verificação via `POST /imports` com consulta de 1 a 5 s e pausa em segundo
  plano, nova tentativa de localização (`FAILED`), confirmação com `REJECT` na rota escolhida ou na nova rota do dia.
- Backend: `GET /routes` traz `status` e `progress` em cada resumo (um `@EntityGraph`, sem N+1).
- Componentes: `TdTextField` com várias linhas, texto de ajuda, capitalização e `onChanged`; `TdPrimaryButton` com
  `focusNode`. `ConflictFailure` carrega `lineNos` e `blockers` do problema.
### Changed (ciclo 3.2.1)
- A tela provisória "Sessão ativa" saiu; o plano da conta continua em Ajustes.
### Fixed (ciclo 3.2.1)
- Diálogo de corrigir linha descartava o controlador durante a animação de saída (erro ao salvar).
- "Próximo" no campo Número parava no interruptor S/N e fechava o teclado.
### Added (ciclo 3.1.4 — Settings, Security & Privacy, CTO REVIEW 010, 2026-12-17)
- Tela de Ajustes (Conta, Preferências, Privacidade, Sobre, Sair) com Minha conta, troca de senha com
  reautenticação, Segurança e sessões (encerrar uma, as outras ou todas), Métodos de acesso (Google/Apple prontos,
  desligados sem credenciais), Aparência, Aplicativo de navegação, Sons e vibrações, Centro de privacidade,
  Exportar meus dados (JSON pela folha de compartilhamento) e Excluir conta.
- Backend: `/api/v1/account` (12 endpoints), sessões revogáveis `auth_session` + claim `sid` (ADR-0010), autenticação
  recente (403 `REAUTHENTICATION_REQUIRED`), SPI `PersonalDataContributor`, exclusão idempotente com recibo sem
  e-mail e purga agendada. Migration V17.
- Componentes: botão destrutivo, `TdChoiceTile`, `TdSwitchTile`, feedback tátil; token `fieldOutline`.
### Fixed (ciclo 3.1.4)
- Logout podia ser revertido na reabertura quando o armazenamento seguro falhava ao apagar.
- Access token continuava válido até expirar depois de logout, troca de senha ou exclusão.
- Cliente Dart quebrava ao receber `null` num enum (47 pontos; pós-processamento `tool/patch_nullable_enums.dart`).
- Seleção de opção não era anunciada a leitores de tela; títulos quebravam no meio da palavra em 320 pt.
- Textos de recuperação de senha prometiam e-mail e prazo fixo.
### Added (ciclo 3.1.3 — Authentication & Account Foundation, CTO REVIEW 009, 2026-12-17)
- Telas de entrar, criar conta (entra sozinha depois), esqueci a senha e nova senha; aviso de sessão expirada.
- Backend: `POST /auth/password/forgot|reset` (token de uso único com hash, 30 min, revoga sessões; adaptador de
  e-mail de desenvolvimento em arquivo; 503 sem provedor) e `POST /auth/federated/{nonce,google,apple}` (ID token
  validado no servidor, uso único, nonce Apple, sem vínculo automático por e-mail). Migrations V15 e V16. ADR-0009.
- Início provisório mostra o plano da conta (primeira chamada protegida do app).
### Fixed (ciclo 3.1.3)
- Par de tokens gravado num único registro versionado (`session.v1`); falha no meio não mistura nem restaura sessão.
- Resposta (200 ou erro) de uma sessão encerrada não chega mais à sessão nova; pedidos em voo são cancelados no logout.

### Added (ciclo 3.1.2 — Design System, Initialization & Navigation, CTO REVIEW 008, 2026-12-17)
- Design system em `apps/mobile/lib/core/design`: tokens (cores com contraste ajustado no tema claro, tipografia do
  sistema, espaços, raios, movimento), `TdTheme`/`TdThemes` e 14 componentes com estados; catálogo só em dev.
- Splash nativa Android (inclui API do Android 12+) e iOS, clara/escura, com a marca provisória gerada do mesmo desenho.
- `AppSession` (estados de abertura sem rede) e `go_router` 18.2.1 com redirecionamento puro e testado.
- Testes: componentes, acessibilidade (toque, rótulos, contraste), larguras 320–430 com texto 2x, navegação, goldens.
- Docs: `DESIGN_SYSTEM.md`, `PRIVACY_BY_DESIGN.md`, cronograma novo da Fase 3.
### Fixed (ciclo 3.1.2)
- Renovação de sessão iniciada antes do logout regravava os tokens; a recusa de um refresh antigo apagava a sessão nova.
- Pedido iniciado pela conta A podia ser repetido (após 401 ou falha transitória) com o login da conta B.
- Indicador de carregamento quase invisível no tema claro; valor das linhas de configuração em texto pequeno.

### Added (ciclo 3.1.1 — Mobile Foundation, CTO REVIEW 007, 2026-12-17)
- `apps/mobile`: fundação Flutter 3.50.3 (Android e iOS): `AppConfig` por ambiente com HTTPS obrigatório fora de dev,
  Dio com sessão Bearer (um único refresh para 401 simultâneos, rotação persistida no Keychain/Keystore), repetição
  limitada só onde é segura, `ApiFailure` a partir de RFC 9457, log sem tokens/corpo/endereços, pt-BR, tela técnica.
- Cliente Dart gerado do contrato por `swagger_parser` 2.4.0 (`tool/generate_api.sh`); CI `mobile-ci` confere se está
  em dia. 31 testes de unidade/widget + 3 contra o backend real.
- App validado no emulador Android 17 e no simulador iOS 27.3 (build de debug, chamada real ao backend e servidor fora do ar).
### Fixed (ciclo 3.1.1)
- OpenAPI: usuário autenticado não aparece mais como parâmetro em 30 operações; status reais 201/202/204 com
  `Location`/`Retry-After`; esquema Bearer JWT e operações públicas; erros como Problem Details; campos opcionais
  anuláveis (o backend envia `null` explícito e o cliente gerado quebrava); `operationId`/tags estáveis.
- Otimização: reenvio idêntico com `Idempotency-Key` e aprovações, depois de a rota mudar, devolvia 409
  `RELAXATION_OUTDATED` em vez do pedido original.
### Fixed (ciclo 2.5.7 — CTO REVIEW 006, 2026-12-16)
- Revisão da rota passa a mudar com o plano (partida, destino, `endMode`, veículo, data, arquivamento; V12): proposta
  antiga não é aplicada; respostas de planejamento devolvem a revisão atual.
- Geocodificação: estado final `FAILED` (V13), `POST /imports/{id}/geocoding/retry`, pino manual a partir de `FAILED`,
  resultado de tentativa antiga descartado.
- Memória de endereços: chave com bairro e UF, complemento à parte (V14); memória ambígua vira sugestão
  (`USER_MEMORY`, `MEMORY_NEEDS_CONFIRMATION`).
- Fila de otimização: fencing por tentativa, cancelamento interrompe o OR-Tools (`Solver.makeCustomLimit`), teto global
  respeitado com pedidos simultâneos, 400 para `currentPosition` fora de faixa e `constraint` desconhecida.
### Added (ciclo 2.5 — CTO REVIEW 005, 2026-12-15)
- 2.5.1: grupos espaciais por número (V9), consulta com UF/bairro/complemento, sufixo/KM/lote, `MATCHED` estrito,
  ordem determinística, `NOT_LOADED`/`UNAVAILABLE`, proveniência, limiares configuráveis.
- 2.5.2–2.5.3: geocodificação na importação (worker, V10), candidatos, `PUT …/location` (candidato ou pino validado),
  memória privada (`/api/v1/address-memory`), agrupamento confirmado pela geografia ou pelo usuário, revisão da rota por
  triggers.
- 2.5.4–2.5.5: fila PostgreSQL e API assíncrona `/routes/{id}/optimizations` (V11), limites por plano, idempotência,
  cancelamento, recuperação, reotimização, versões imutáveis, explicação estruturada.
- 2.5.6: benchmark ponta a ponta real (10–200), amostra independente nova de geocodificação, `openapi.json`,
  `scripts/dev-fixtures.sh`, `MOBILE_IMPLEMENTATION_PLAN.md`, `PHASE2_REVIEW.md`.
### Added (ciclo 2.4 — geocodificação, 2026-12-15)
- Módulo `geocoding`: `GeocodingPort` e `CnefeGeocoder` sobre o CNEFE 2022 (IBGE) — candidatos com precisão
  (`ROOFTOP`…`LOCALITY`), confiança e motivos; status `MATCHED`, `NEEDS_REVIEW`, `AMBIGUOUS`, `NOT_FOUND`,
  `OUT_OF_COVERAGE`.
- Migração V8: schema `geo` (público, sem FK para dados de usuários), `pg_trgm`, logradouros e números.
- `infrastructure/geocoding/load-cnefe.sh` (carga medida: 6,26 M registros em 70 s, 415 MB de RAM, 710 MB em disco) e
  `osm_reference.py` (referência independente de locais públicos do OSM).
- Benchmarks sob demanda: correspondência com ruído (dev × avaliação) e referência OSM; encaixe na via medido.

### Fixed (CTO REVIEW 004, 2026-12-15)
- Objetivo DURATION do OR-Tools contava deslocamento e atendimento duas vezes (arco + span): agora arco + custo da
  folga (espera), igual à duração do validador. Regressão contra força bruta.
- Reotimização com retorno: o fim volta a ser a partida original (destino fixo no problema futuro), não a posição
  atual. Histórico real de execução preservado.
- Janela obrigatória vencida e travas impossíveis não são mais relaxadas sozinhas: conflito com decisão pendente
  bloqueia a reotimização até aprovação explícita.
- Memória nativa do OR-Tools liberada com `delete()` explícito (RSS crescia 174 → 763 MB em 300 resoluções).
- `Solver.FailException` na montagem do modelo (ex.: janela além do horizonte) vira "sem solução" em vez de erro.
- Janelas obrigatórias: penalidade alta só na busca, validação continua rígida; o solver passou a achar rotas viáveis
  conhecidas (antes falhava com 20 paradas).
- Workflow `osrm-real`: entradas só por variáveis de ambiente, validação de extrato e recorte, health check que falha.
### Added (CTO REVIEW 004)
- `OptimizationConcurrencyLimiter` (1 por usuário, teto por instância), cenário `JANELAS_VIAVEIS` com certificado de
  viabilidade, ganhos separados em distância, duração e pontuação, `OrToolsStressProbe`, `FirstSolutionExperiment`.
- Viabilidade do CNEFE 2022 e especificação de inteligência geográfica (`docs/research/GEOCODING_RESEARCH.md` §6–7).
### Added
- Fase 2 / ciclo 2.3 — Google OR-Tools 9.15.6755 (nativo só da plataforma do build via perfis Maven):
  `OrToolsSolver` (retorno, destino fixo, destino aberto, janelas obrigatórias e de preferência, espera e
  atendimento, travas e visitadas por dimensão de posição, arcos inalcançáveis removidos, limite de tempo por tamanho)
  e `RouteOptimizer` (mesma matriz e objetivo para ORIGINAL_ORDER, NEAREST_NEIGHBOR e OR-Tools, validação
  independente de todas, melhor válida vence, `OPTIMAL` só com prova).
- Restrições obrigatórias × preferências no validador (`HARD`/`SOFT`, `PREFERRED_WINDOW_MISSED`, `lateS`).
- Preparação da reotimização: `FutureRoute` (histórico separado, origem = posição atual, janelas deslocadas, travas
  reindexadas) e `ConflictDetector`.
- `OptimizationBenchmark` (sob demanda) com matrizes sintéticas e do OSRM real, memória de heap e do processo;
  resultados em `docs/research/OPTIMIZATION_BENCHMARK.md`.
- `OrToolsMemoryProbe` (sob demanda): memória nativa do OR-Tools medida numa JVM nova por tamanho.
- Workflow opcional `osrm-real` (disparo manual) com OSRM real, sem afetar o CI padrão.
- Pesquisa de geocodificação, limites de encaixe revisados e plano de confirmação geográfica dos agrupamentos
  (`docs/research/GEOCODING_RESEARCH.md`).
- Fase 2 / ciclo 2.2 — `RoutingPort` e adapter OSRM `/route` (geometria `polyline6`, trechos, `NoRoute` como
  resultado de domínio); distância de encaixe na via em `/table` e `/route` (`poorlySnapped`); serviço `osrm` no
  Docker Compose (perfil `routing`, MLD, `--max-table-size 250`, `--mmap`, health check com consulta real);
  `infrastructure/routing/prepare-osrm.sh` com medição de tempo e pico de RAM; teste de contrato com o motor real
  (`OsrmContractIT`, só com `OSRM_URL`).
- CTO REVIEW 002: limite de lotes abertos (`IMPORT_LIMIT_REACHED`), expurgo de lotes configurável (desligado),
  `standalone` por linha, `onDuplicateParcel` no commit, migração V7 com FKs compostas de dono.
- `docs/architecture/OPTIMIZATION_PLAN.md` (plano do OR-Tools) e `docs/architecture/INTEGRATION_REQUIREMENTS.md`.
### Changed
- Problemas de importação com 4 categorias (`WARNING`, `CORRECTABLE`, `BLOCKING`, `NEEDS_LOCATION`) e `acceptable`;
  aceitar problema impeditivo ⇒ 409 `ISSUE_NOT_ACCEPTABLE`.
- Commit: `parcelsAlreadyInRoute` substituído por `skippedDuplicateLineNos`; encomenda já na rota ⇒ 409
  `PARCEL_ALREADY_IN_ROUTE` por padrão.
- Limitador de tentativas atômico (`tryAcquire`) e com teto de memória; login reserva a tentativa antes de conferir a
  senha.
- Idempotência das transições compara o conteúdo do pedido e resolve tentativas simultâneas.
### Fixed
- `LINE_TOO_LONG` não saía depois da correção manual; CEP inválido sem cidade não acusava falta de localidade.
- Fase 2 / ciclo 2.1 — módulos `routing` e `optimization`: `DistanceMatrixPort` e `TravelMatrix` (assimétrica,
  inalcançável explícito, sem estimativa em linha reta), adapter OSRM `/table` com timeouts e códigos de erro,
  `OptimizationProblem` (travas, paradas visitadas, janelas, modos de término), `RouteValidator` independente
  (cobertura, duplicatas, travas, visitadas, trechos impossíveis, janelas, totais pela matriz) e baselines
  ordem original e vizinho mais próximo; 23 testes unitários novos, incluindo propriedade em 1.000 instâncias.
- Fase 1 / ciclo 7 — fechamento da Fase 1: varredura automática de autenticação e BOLA em todos os endpoints com
  inventário obrigatório (`ApiSecuritySweepIT`); máscara de segredos e dados pessoais nos logs (`LogMasker`,
  conversores Logback, `logback-spring.xml`) com teste do fluxo completo (`LogPrivacyIT`); erros de framework em
  RFC 9457 com `code` e sem ecoar valores; revisão da fase (docs/handoff/PHASE1_REVIEW.md); 14 testes unitários e
  10 de integração novos.
### Changed
- `logout-all` passa a usar `CurrentUser` como os demais endpoints; handler de erros de identity com precedência
  explícita sobre o handler global.
- Fase 1 / ciclo 6 — módulo `subscriptions`: planos, entitlements e assinaturas como dados (ADR-0008), catálogo de
  chaves no código, `GET /api/v1/me/entitlements`, `GET /api/v1/plans`, limite `route.max_stops` aplicado no commit da
  importação (403 `ENTITLEMENT_EXCEEDED`, sem efeito parcial), plano padrão configurável e vigência por data;
  migração V6 com os planos semeados; docs/product/PLANS.md; 1 teste unitário e 7 de integração novos.
- Fase 1 / ciclo 5 — módulo `routes`: rotas do dia (`/api/v1/routes`), commit do lote de importação em paradas e
  encomendas (junta encomendas do mesmo local, inclusive com paradas existentes), versões imutáveis da sequência
  (`IMPORT`, `MANUAL`), ordem manual com travas e paradas visitadas respeitadas, planejamento por parada (prioridade,
  trava, janela, tempo de atendimento, notas), máquina de estados da encomenda com eventos append-only e
  `Idempotency-Key`, status e progresso derivados, próxima parada; APIs públicas `VehicleDirectory` e
  `ImportCommits`; migração V5; 106 testes unitários e 11 de integração novos.
- Fase 1 / ciclo 4 — módulo `addresses`: parser determinístico de endereço brasileiro (rua, número, complemento,
  bairro, cidade, UF, CEP, id da encomenda), normalização, validação CEP × UF, detecção de duplicidades e
  agrupamento de encomendas do mesmo prédio em uma parada; `POST/GET /api/v1/imports` e revisão por linha
  (`PUT .../lines/{lineNo}`: aceitar, corrigir, ignorar); migração V4; dataset sintético rotulado de 100 linhas
  e benchmark (docs/research/ADDRESS_PARSING.md); 33 testes unitários e 9 de integração novos.
### Changed
- Contrato: importação deixa de ser aninhada em `/routes/{id}`; o lote liga-se à rota no commit (ciclo 5).
- Fase 1 / ciclo 3 — módulos `users` e `vehicles`: `GET/PUT /api/v1/me` (perfil e preferências) e CRUD de
  `/api/v1/vehicles` com custo/km calculado (preço ÷ consumo) ou informado, avisos (moto roteada como carro),
  arquivamento, lock otimista por `version` e teto de 20 veículos ativos; migração V3; `CurrentUser` e erros
  padronizados (`NOT_FOUND`, `VERSION_CONFLICT`, `VALIDATION_FAILED`) em `platform`; primeiro teste de acesso
  cruzado entre usuários (BOLA); 12 testes unitários e 14 de integração novos.
### Changed
- Contrato: perfil e veículos usam PUT (substituição completa) em vez de PATCH.
- Fase 1 / ciclo 2 — módulo `identity`: cadastro, login, refresh rotativo com detecção de reuso, logout e
  logout-all (`/api/v1/auth/*`); senhas Argon2id; access token JWT RS256 de 15 min validado pelo resource server;
  refresh opaco de 30 dias guardado só como SHA-256; rate limit por IP e por conta (429 + `Retry-After`);
  migração V2 (`app_user`, `refresh_token`); UUIDv7 para IDs; 26 novos testes unitários e 18 de integração.
### Changed
- 401 agora traz `WWW-Authenticate: Bearer` (antes: sem desafio).
- Perfil `prod` exige `JWT_PRIVATE_KEY_PEM` (RSA ≥ 2048 bits, PKCS#8); sem ela, a aplicação não sobe.
- Fase 1 / ciclo 1: scaffold do backend (Spring Boot 4.2.0, Java 21, Maven Wrapper), Spring Modulith 2.2.0
  com teste de fronteiras, Flyway V1 (postgis, citext), segurança stateless negar-por-padrão (401 sem
  desafio Basic), Actuator health/info, springdoc (desligado no perfil `prod`), imagem PostgreSQL 18 +
  PostGIS 3.7 multi-arch, docker-compose de dev (porta 5433), Testcontainers, workflow GitHub Actions.
### Changed
- ADRs 0001–0008 aprovadas pelo PO (status Aceita).
- Fase 0: documentação fundamental (visão, PRD, arquitetura, modelo de dados, custos,
  threat model, LGPD, ADRs 0001–0008, roadmap, backlog, contratos de API, handoff).
- `.mcp.json` com GitHub MCP remoto em modo somente leitura (requer token do usuário).
- `CLAUDE.md`, `.gitignore`, `.env.example`.
