# Backlog priorizado

_2026-12-12 · Prioridade: P0 (MVP crítico) · P1 (MVP) · P2 (pós-MVP). Status: TODO/DOING/DONE/BLOCKED._

## EPIC-00 Fundação (Fase 0)
| ID | Item | Prioridade | Status |
|---|---|---|---|
| F0-01 | Auditoria do ambiente | P0 | DONE |
| F0-02 | Investigar repositório de engenharia reversa (REA) | P0 | DONE (confirmar com PO se é o recurso correto) |
| F0-03 | MCPs prioritários | P0 | DONE parcial — GitHub BLOCKED por token |
| F0-04 | Docs fundamentais, ADRs, custos, threat model | P0 | DONE |
| F0-05 | Pesquisa RotaZapZap, VamAI, Routal | P1 | TODO |
| F0-06 | Roteiro de entrevistas com entregadores | P1 | TODO |

## EPIC-01 Plataforma backend (Fase 1)
- **US-101** Como dev, quero um scaffold Spring Boot com Postgres/PostGIS, Flyway e CI para desenvolver com segurança.
  - AC: `./mvnw verify` verde localmente e no GitHub Actions; Testcontainers com imagem PostGIS; Actuator `/health`.
  - P0 · depende de ADR-0001/0002 · **DONE localmente (2026-12-12)** — CI escrito mas ainda não executado (sem remoto)

## EPIC-02 Identidade (Fase 1)
- **US-201** Cadastro e login. AC: senha com hash forte; e-mail duplicado ⇒ 409 genérico; login devolve access+refresh. P0 · **DONE (2026-12-12, ciclo 2)** — Argon2id; 409 `EMAIL_UNAVAILABLE`.
- **US-202** Refresh rotativo com detecção de reuso. AC: reutilizar refresh antigo revoga a família (teste). P0 · **DONE (2026-12-12, ciclo 2)** — teste `reusingARotatedRefreshTokenRevokesTheWholeFamily`.
- **US-203** Logout e logout-all. P0 · **DONE (2026-12-12, ciclo 2)**.
- **US-204** Recuperação de senha. AC: resposta idêntica para e-mail inexistente; token uso único, expira. P1 · **BLOCKED** — precisa de decisão de provedor de e-mail (custo). Verificação de e-mail idem.
- **US-205** Rate limiting em `/auth/*`. AC: N tentativas ⇒ 429. P0 · **DONE (2026-12-12, ciclo 2)** — por IP (30/min) e por conta (5 falhas/15 min), em memória.

## EPIC-03 Perfil e veículos (Fase 1)
- **US-301** Perfil e preferências (app de navegação preferido). P1 · **DONE (2026-12-12, ciclo 3)** — `GET/PUT /me`.
- **US-302** CRUD de veículos com custo/km calculado (consumo × preço) e sobrescrevível. AC: valores em centavos; validação de faixas. P1 · **DONE (2026-12-12, ciclo 3)** — custo/km com 2 casas de centavo; arquivamento; teste de BOLA.

## EPIC-04 Importação de endereços (Fase 1)
- **US-401** Colar lista de endereços. AC: cada linha vira `import_line` com campos parseados e `issues`. P0 · **DONE (2026-12-12, ciclo 4)** — `POST /imports` (PASTE).
- **US-402** Importar CSV com mapeamento de colunas. AC: limite de tamanho; fórmulas CSV neutralizadas. P1 · **TODO** — adiado do ciclo 4 (P1); precisa de leitor de CSV e mapeamento de colunas.
- **US-403** Detectar duplicados/incompletos/CEP incompatível. AC: dataset sintético de 100 linhas com casos rotulados; precisão medida e registrada. P0 · **DONE (2026-12-12, ciclo 4)** — 100 linhas sintéticas; ver docs/research/ADDRESS_PARSING.md (números otimistas, validar em campo).
- **US-404** Agrupar encomendas no mesmo endereço em uma parada. AC: 3 encomendas ⇒ 1 parada, 3 parcels; nada descartado. P0 · **DONE (2026-12-13, ciclo 5)** — commit do lote cria 1 parada com N encomendas (teste).

## EPIC-05 Rotas e execução (Fase 1 API / Fase 3 app)
- **US-501** Criar rota com início/fim/retorno. P0 · **DONE (2026-12-13, ciclo 5)**.
- **US-502** Ordem manual gera versão. P0 · **DONE (2026-12-13, ciclo 5)** — respeita travas e paradas visitadas.
- **US-503** Máquina de estados por encomenda. AC: todas as transições inválidas ⇒ 409 (teste parametrizado). P0 · **DONE (2026-12-13, ciclo 5)** — 49 combinações testadas; eventos com horário do dispositivo; idempotência.
- **US-504** Prioridade, trava de posição, janela de horário por parada. P1 · **DONE (2026-12-13, ciclo 5)** — trava = posição atual.
- **US-505** Abrir navegação externa (Google Maps/Waze) por deep link. P0 (Fase 3)

## EPIC-06 Otimização (Fase 2)
- **US-601** Adapter OSRM `/table` e `/route` atrás das portas. AC: matriz assimétrica; inalcançáveis sinalizados. P0 · **DONE (2026-12-13, ciclo 2.2)** — `/table` e `/route` validados no OSRM real (SP + Campinas); medições em docs/research/OSRM_MEASUREMENTS.md.
- **US-602** Otimizador OR-Tools com limite de tempo. P0 · **DONE (2026-12-13, ciclo 2.3; corrigido 2026-12-15, CTO REVIEW 004)** — objetivo alinhado ao validador, `delete()` nativo, janelas obrigatórias achando rota viável conhecida.
- **US-603** Validador independente + baseline NN. AC: propriedade testada em 1.000 instâncias sintéticas: todas as paradas, sem duplicatas, travas respeitadas. P0 · **DONE (2026-12-13, ciclo 2.1)** — propriedade em 1.000 instâncias sintéticas × 2 objetivos.
- **US-604** Reotimizar restantes preservando concluídas. P0 · **DONE (2026-12-15, ciclo 2.5.5)** — API `REOPTIMIZE`: posição atual, histórico real, destino original, aprovação por restrição + revisão.
- **US-605** Benchmarks 10/20/50/100/200 (tempo, memória, distância, duração, violações, vs. baseline). P0 · **DONE (2026-12-13, ciclo 2.3)** — sintético + OSRM real, 10–200 paradas, ver docs/research/OPTIMIZATION_BENCHMARK.md.
- **US-606** Geocoding: base própria CNEFE + benchmark com referência independente e ≥ 2 provedores. P0 · **DONE PARCIAL (2026-12-15)** — CNEFE SP + Campinas integrado à importação; avaliado em 2 amostras OSM independentes. Pendente: ≥ 2 provedores externos (autorização) e licença comercial.
- **US-608** Limite de otimizações simultâneas. P1 · **DONE (2026-12-15, ciclo 2.5.4)** — 1 ativa por rota/usuário, diárias por plano, teto da fila e de execução (instância e global).
- **US-607** Explicação estruturada de mudanças na reotimização. P1 · **DONE (2026-12-15, ciclo 2.5.4)** — `proposal.explanation` (economia física × pontuação, paradas movidas, restrições, avisos), sem IA.

## EPIC-07 Memória de endereços (Fase 1 API / Fase 3 app)
- **US-701** Corrigir pino e entrada; observações; recorrência. P1 · **DONE (2026-12-15, ciclo 2.5.3)** — pino validado + entrada + memória privada reaproveitada e apagável. Observações por endereço: pendente.

## EPIC-08 Offline e sync (Fase 3)
- **US-801** Persistência local da rota atual. P0
- **US-802** Fila idempotente + `/sync`. AC: reenvio da mesma operação ⇒ `DUPLICATE`, sem efeito; conflito ⇒ regra documentada (servidor vence para estados finais). P0

## EPIC-09 Planos (Fase 1)
- **US-901** Entitlements configuráveis e checagem de `route.max_stops`. AC: nenhum preço/limite hardcoded. P1 · **DONE (2026-12-13, ciclo 6)** — valores além de Free=20 são hipóteses (docs/product/PLANS.md).

## EPIC-10 Segurança e LGPD (contínuo)
- **US-1001** Testes automáticos BOLA em todos os endpoints. P0 · **DONE (2026-12-13, ciclo 7)** — `ApiSecuritySweepIT`: inventário obrigatório, 401 e BOLA em todos os endpoints.
- **US-1002** Mascaramento de PII em logs + teste. P0 · **DONE (2026-12-13, ciclo 7)** — máscara no Logback + `LogPrivacyIT` no fluxo completo.
- **US-1003** Exclusão de conta e anonimização por retenção. P1
- **US-1004** Auditoria do APK release com REA (Fase 4). P1

## EPIC-R2 Correções da CTO REVIEW 002 (2026-12-13)
Regressões escritas antes das correções; todas falharam contra o código anterior (`target/cto-review-002-before.log`).
| Item | Problema | Correção | Teste | Status |
|---|---|---|---|---|
| R2-1 | `ACCEPTED` liberava qualquer erro | categorias `WARNING`/`CORRECTABLE`/`BLOCKING`/`NEEDS_LOCATION`; aceitar impeditivo ⇒ 409; impeditivo novo rebloqueia linha aceita; CEP inválido sem cidade ⇒ `MISSING_LOCALITY` | `CtoReview002RegressionIT` item1 (3) | DONE |
| R2-2 | `LINE_TOO_LONG` não saía após correção | só bloqueia enquanto não `FIXED`; histórico em `rawTruncated` | item2 | DONE |
| R2-3 | encomenda já na rota era duplicada | `onDuplicateParcel=REJECT` (padrão, 409 com linhas) ou `SKIP` (informado) | item3, `RouteIT`, `RouteTest` | DONE |
| R2-4 | agrupamento textual tratado como certeza | `basis = TEXTUAL_KEY` na prévia e `groupingBasis` na parada; `standalone` separa; confirmação geográfica no 2.4 | item4 | DONE |
| R2-5 | limitador não atômico (64 de 64 passaram com limite 5) e memória sem teto | `tryAcquire` sincronizado; teto de chaves com remoção de vencidas e mais antigas | `AttemptLimiterRaceTest` (20×), `AttemptLimiterTest` | DONE |
| R2-6 | lotes sem limite nem retenção | 20 lotes abertos por usuário; expurgo configurável **desligado** (proposta 7/30 dias) | `ImportRetentionIT` | DONE (política aguarda PO/jurídico) |
| R2-7 | banco aceitava mistura de donos | FKs compostas com `user_id` (V7) entre lote, linha, rota, veículo, parada, encomenda e evento | item7 | DONE |
| R2-8 | concorrência com mesma chave ⇒ 7 de 8 recebiam 409; payload divergente era aceito | impressão do pedido + reavaliação em transação nova | item8 (2) | DONE |

## EPIC-R6 Final Backend Hardening (CTO REVIEW 006, ciclo 2.5.7, 2026-12-16)
Cada item foi reproduzido antes da correção (teste falhando ou leitura do código registrada no handoff).
| Item | Problema | Correção | Teste | Status |
|---|---|---|---|---|
| R6-1 (P0) | mudar partida/destino/`endMode` não mudava `route.revision`: proposta antiga continuava aplicável; respostas traziam revisão antiga | trigger V12 nas colunas do plano; respostas leem a revisão do banco após o flush | `OptimizationIT` (+3) | DONE |
| R6-2 (P1) | linha ficava `PENDING` para sempre após `maxAttempts`; resultado de tentativa antiga podia sobrescrever | estado `FAILED` (V13), `POST /imports/{id}/geocoding/retry`, pino manual a partir de `FAILED`, fencing por `geo_claimed_at` | `ImportGeocodingIT` (+3), `ApiSecuritySweepIT` | DONE |
| R6-3 (P1) | chave da memória sem bairro/UF e sem complemento: homônimos e entradas diferentes colidiam | chave com bairro + UF + CEP, complemento à parte (V14); sem CEP ou complemento diferente ⇒ só sugestão | `AddressMemoryKeyTest` (4), `ImportGeocodingIT` (+1) | DONE |
| R6-4 (P1) | tentativa antiga da mesma instância gravava resultado/heartbeat; cancelamento esperava o limite do OR-Tools; teto global furado com usuários simultâneos (8 de 8 com teto 2); posição/aprovação inválidas ⇒ 500 | fencing por worker + nº da tentativa; `Solver.makeCustomLimit`; advisory lock da fila; validação ⇒ 400 | `OptimizationIT` (+4), `OptimizationQueueLimitIT` | DONE |
| R6-5 | contratos desatualizados | `API_CONTRACTS.md` + `openapi.json` regenerado; offline/sync documentado como não implementado | `OpenApiExportIT` | DONE |

## EPIC-11 App mobile — fundação e auth (Fase 3, ciclo 3.1)
| ID | História / tarefa | Critério de aceitação | Prioridade | Status |
|---|---|---|---|---|
| US-1101 | Contrato OpenAPI fiel ao comportamento real | sem usuário como parâmetro; 201/202/204; Bearer; Problem; opcionais anuláveis; `OpenApiExportIT` cobra | P0 | ✅ 3.1.1 |
| US-1102 | Replay idempotente com aprovações após mudança de revisão | mesma chave+corpo ⇒ pedido original; aprovação velha em pedido novo ⇒ 409 | P0 | ✅ 3.1.1 |
| US-1103 | Fundação Flutter (config, rede, sessão, erros, log, pt-BR) | analyze limpo; testes verdes; roda no emulador | P0 | ✅ 3.1.1 (Android) |
| US-1104 | Cliente Dart gerado e reproduzível | `tool/generate_api.sh`; CI falha se divergir | P0 | ✅ 3.1.1 |
| US-1105 | Build iOS no simulador | `flutter build ios --simulator` verde | P1 | ✅ 3.1.1 (simulador iOS 27.3, 2026-12-17) |
| US-1106 | Telas de cadastro/login e recuperação; Apple e Google | fluxo completo no emulador e no simulador; tokens só no armazenamento seguro | P0 | ✅ 3.1.3 (e-mail/senha e recuperação ponta a ponta; Google/Apple prontos, aguardam credenciais do PO) |
| US-1115 | Par de tokens consistente diante de falhas | registro único versionado; falha em qualquer escrita não deixa sessão misturada nem restaurável | P0 | ✅ 3.1.3 |
| US-1116 | Resposta de sessão antiga não chega à nova | 200/4xx/5xx de A depois do login de B é descartado; pedidos de A cancelados no logout; providers por geração | P0 | ✅ 3.1.3 |
| US-1117 | Recuperação de senha segura | resposta uniforme, token com hash, uso único, 30 min, limite, revoga sessões; 503 sem provedor de e-mail | P0 | ✅ 3.1.3 (envio real depende de provedor) |
| US-1118 | Login social validado no servidor | assinatura/emissor/audiência/validade, uso único, nonce Apple, sem vínculo automático por e-mail | P0 | ✅ 3.1.3 (ADR-0009 proposta) |
| US-1119 | Vincular Google/Apple a uma conta existente provando a posse | login com senha antes de vincular; desvincular | P1 | ✅ 3.1.4 (código pronto; Google/Apple aguardam credenciais) |
| US-1120 | Credenciais reais Google/Apple, provedor de e-mail e domínio para links | ver MOBILE_IMPLEMENTATION_PLAN §10.3 | P0 | ⏳ PO |
| US-1107 | Design system provisório | tokens, temas claro/escuro, componentes com estados, contraste ≥ 4,5, larguras 320–430 | P0 | ✅ 3.1.2 |
| US-1109 | Sessão encerrada não volta e não vaza para outra conta | refresh antigo não grava após logout nem apaga sessão nova; pedido de A nunca repetido com B | P0 | ✅ 3.1.2 |
| US-1110 | Splash nativa e estados de abertura | sem flash branco, sem atraso, sem rede; falha de leitura com "Tentar de novo" | P0 | ✅ 3.1.2 |
| US-1111 | Navegação declarativa protegida | sem laços; logout limpa histórico; voltar do Android e gesto do iOS; dev só em dev | P0 | ✅ 3.1.2 |
| US-1112 | Privacy by Design documentado | inventário, retenção proposta, exclusão/exportação, pontos jurídicos | P1 | ✅ 3.1.2 |
| US-1113 | Configurações, privacidade e exclusão de conta | exportar/excluir dados; sessões | P1 | ✅ 3.1.4 |
| US-1130 | Logout que não "volta" quando o armazenamento seguro falha | reabrir o app depois de falha não restaura a sessão | P0 | ✅ 3.1.4 |
| US-1131 | Encerrar sessão derruba o acesso na hora (sem esperar o token expirar) | logout, todos os aparelhos, troca/redefinição de senha, exclusão | P0 | ✅ 3.1.4 (ADR-0010) |
| US-1132 | Preferências: tema, aplicativo de navegação, vibração | tema aplicado na hora; navegação salva na conta | P1 | ✅ 3.1.4 (abrir o app de navegação: 3.4) |
| US-1133 | Textos legais (termos, política) e decisões de retenção | links em Ajustes → Sobre; prazos aprovados | P1 | ⏳ PO + jurídico |
| US-1114 | OCR de etiquetas no aparelho | sem guardar foto; alternativa manual | P1 | 🟡 3.2.2: uma etiqueta por vez, em revisão (CTO REVIEW 012); leitura contínua (US-1215) em revisão |
| US-1108 | Nulabilidade explícita no backend (JSpecify) | campos sempre presentes viram obrigatórios no contrato | P2 | ⏳ |

## EPIC-12 App mobile — Home e entrada de endereços (Fase 3, ciclo 3.2)
| ID | História / tarefa | Critério de aceitação | Prioridade | Status |
|---|---|---|---|---|
| US-1201 | Home do dia com rotas e progresso reais | dia local; carregando/vazio/erro; nada criado ao abrir; várias rotas com escolha explícita | P0 | ✅ 3.2.1 |
| US-1202 | Digitar um endereço | campos do parser preservados; validação no aparelho; S/N | P0 | ✅ 3.2.1 |
| US-1203 | Colar lista | linhas vazias ignoradas; limites 50.000/500/300; duplicidades sinalizadas; área de transferência só no toque | P0 | ✅ 3.2.1 |
| US-1204 | Verificar e adicionar à rota | lote antes da rota; consulta 1–5 s com pausa; `FAILED` com nova tentativa; `REJECT`; reconciliação após timeout | P0 | ✅ 3.2.1 |
| US-1205 | Autocompletar de CEP (RF-04.1) | fonte aprovada pelo PO, sem enviar dados a terceiros sem base legal | P1 | ⏳ PO (sem fonte aprovada) |
| US-1206 | Revisão avançada: candidatos, confirmar agrupamento, pino, remover linha no servidor | `GROUP_NOT_CONFIRMED` e `NEEDS_REVIEW` resolvidos no app | P0 | 🟡 parcial (`25bc50b`, CTO REVIEW 014-A): busca, candidatos, confirmar e separar, na `main`; correções 014-A-R1 (`0760d79`) aprovadas pelo CTO. 014-B.1 (ajuste manual com seletor de teste, `9df9ba3`) aprovada tecnicamente pelo CTO em 26/12/2026, na `main` pelo PR #4 (`a2814c7`). 014-B.2 (mapa real com MapLibre e Stadia) implementada na branch `feat/014-b2-mapa-real` (`0f159a6`), com as correções da revisão R1 (`734b77e`: chave só ao provedor, troca segura do pino) aprovadas tecnicamente pelo CTO em 26/12/2026 para a validação física interna, sem push; falta validar com chave real em celular físico |
| US-1207 | Reaproveitar o lote ao corrigir (evitar `IMPORT_LIMIT_REACHED`) | correção não cria lote novo a cada verificação, ou lotes abandonados expiram | P1 | 🟡 R1: corrigir/tirar linha na conferência usa o mesmo lote; editar o texto inteiro ou acrescentar linhas ainda cria lote novo |
| US-1208 | Destino e idempotência da confirmação (CTO REVIEW 011-R1) | criação de rota por intenção (`Idempotency-Key`), sem inferência; destino na tela = destino confirmado; sucesso limpa o rascunho; retry de localização único | P0 | 🟡 implementado, aguarda revisão |
| US-1210 | Conferência confiável (CTO REVIEW 012, etapa A) | lote confirmado = lote revisado após resposta perdida/conflito; lote vazio nunca vira rota; contagem por `stats.stops`; destino invalidado exige escolha | P0 | 🟡 implementado, aguarda revisão |
| US-1212 | Leitura de etiqueta sem erro silencioso (revisão do 3.2.2) | remetente nunca sugerido no lugar do destinatário; número, CEP e bairro duvidosos ficam vazios com aviso; nome de pessoa descartado; trecho que pode ser nome ou bairro exige decisão | P0 | 🟡 implementado (`15f0344`, `47385a1`), aguarda revisão. **Risco residual:** nome na mesma linha de um bairro rotulado ("Bairro: Pinheiros Fulano") ainda entra como bairro e pode ser enviado; a conferência mostra o campo. Sem heurística, para não descartar bairros válidos |
| US-1213 | Conflito entre aparelhos na mesma linha (CTO REVIEW 012-R1) | correção só é salva com prova de conteúdo; conflito mostra os dois valores e exige escolha; nada reenviado sozinho | P0 | 🟡 implementado (`554d556`), aguarda revisão |
| US-1214 | Câmera estável ao sair durante a foto (CTO REVIEW 012-R1) | câmera liberada sem depender de quadro; foto atrasada apagada; câmera nova intacta | P0 | 🟡 implementado (`08c5be1`), aguarda revisão; falta aparelho físico (US-1211) |
| US-1215 | Leitura contínua de etiquetas (CTO REVIEW 013) | uma encomenda aceita por vez; foto só com toque; sessão em memória, com desfazer, revisar e descartar; repetição exige escolha; limites do total combinado; um só `POST /imports` | P0 | 🟡 na `main` (`39a5fea`, `f761b3c`); correções da CTO REVIEW 013-R1 na `main` (`90cf672`); falta aparelho físico (US-1211) |
| US-1216 | Lote possivelmente já usado não volta para uma lista nova (CTO REVIEW 013-R1) | dúvida na confirmação bloqueia edição, colagem, digitação, leitura e destino; só a consulta ao mesmo lote resolve; rota diferente é informada; descarte avisa do risco | P0 | 🟡 na `main` (`d33f1e5`) |
| US-1217 | Limite de paradas sem bloqueio indevido (CTO REVIEW 013-R1) | grafia diferente não bloqueia; excesso certo bloqueia; na dúvida avisa e o servidor decide | P1 | 🟡 na `main` (`b018897`) |
| US-1219 | Decisão sem resultado não perde o lote; aviso de local segue o ponto (CTO REVIEW 014-A-R1) | com a consulta falhando, nenhuma entrada muda lote, linhas, destino ou intenção; "Conferir de novo" consulta o mesmo lote, uma vez por toque, sem reenvio; aviso some quando o ponto muda | P0 | ✅ na `main` (`0760d79`), aprovada pelo CTO |
| US-1218 | **Prioritária, backend:** confirmação que termina depois da consulta (CTO REVIEW 014-A) | o `GET` pode dizer "lote aberto" enquanto o `POST` anterior ainda grava, e a pessoa poderia criar outro lote com as mesmas entregas. Corrigido pela ADR-0011: a confirmação exige a versão revisada e a chave, e a recuperação decide a resposta perdida. Continua possível duplicar com dois lotes independentes. A tentativa guardada no aparelho é a US-1220 | P0 | ✅ na `main` (`e39b280`); protocolo aceito pelo CTO |
| US-1220 | **Antes do piloto, app:** tentativa de confirmação sobrevive ao fechamento do app (ADR-0011) | a tentativa é gravada no aparelho antes do envio, por conta, só com identificadores e política. Ao abrir, a lista volta bloqueada até conferir ou descartar. Regras de limpeza, prazo, troca de conta, registro ilegível e lote removido na ADR-0011 | P0 | 🟡 na `main` (`f0c7bb8`), aprovada para o alpha interno. Antes do piloto: reinício em aparelho físico, prazo junto com a retenção do servidor, perda do registro, e o caso de voltar da tela de sucesso e colar outra lista com uma lista posta de lado |
| US-1221 | Rota do dia e resumo no início (pedido do PO) | progresso, próxima parada do servidor e lista na ordem dele, que só é chamada de otimizada quando for; abre sem espera; falha ao atualizar mantém o que havia | P0 | 🟡 em revisão |
| US-1222 | Avisar o cliente pelo WhatsApp (pedido do PO, ADR-0013) | número opcional, só no aparelho, apagado no dia seguinte ou ao sair; mensagem sem endereço; a pessoa envia | P1 | 🟡 em revisão; testar com o WhatsApp instalado |
| US-1223 | Leitura de etiqueta na versão de lançamento do Android | o R8 removia construtores do ML Kit; a leitura funciona no APK de lançamento | P0 | 🟡 corrigido; o CI ainda não testa o APK de lançamento |
| US-1224 | Mostrar no mapa o local sugerido (pedido do PO no iPhone) | marcador diferente do pino escolhido, sem gravar nada sem confirmação | P1 | ⏳ CTO |
| US-1211 | OCR com etiquetas reais e aparelho físico | amostra autorizada (ML, Shopee, Correios), tempo e acerto por campo em campo | P1 | ⏳ PO (amostra e aparelho) |
| US-1209 | Retenção dos lotes abandonados | decisão do PO: prazo de expiração ou descarte explícito do lote pelo app (hoje a limpeza vem desligada e o limite é 20 abertos) | P1 | ⏳ PO |
