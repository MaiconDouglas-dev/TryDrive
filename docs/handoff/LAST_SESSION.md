# HANDOFF — CHATGPT CTO · ciclo 3.2.1

_Sessão de 2026-12-17/18 · Branch `feat/home-entrada-enderecos` (a partir de `878458f`, a `main` com o 3.1.4 e o
PR #1) · **sem push** (aguarda PO). Handoff anterior: `SESSION_2026-12-17_FASE3_CICLO3_1_4.md`._

**Projeto:** Delivery Intelligence / TryDrive (nomes provisórios).

**Fase atual:** Fase 3 — Mobile MVP, ciclo **3.2.1 — Home e entrada de endereços** (CTO REVIEW 011).

**Objetivo:** trocar a tela provisória "Sessão ativa" por uma Home real do dia e permitir digitar ou colar
endereços, verificá-los pela importação do servidor e adicioná-los a uma rota, sem mapa, otimização nem execução.

## 1. O que foi implementado

| Área | Entrega |
|---|---|
| ADR-0010 | Status "Aceita tecnicamente pelo CTO — aceite do PO pendente". O item 7 separa a revogação na Apple planejada do comportamento atual (`NotConfiguredAppleCredentialRevoker`, sempre `NOT_CONFIGURED`; a chave .p8 sozinha não basta). |
| Backend | `GET /routes` devolve `status` e `progress` (paradas, concluídas, encomendas, entregues, falhas, abertas) em cada resumo. Um `@EntityGraph` evita N+1. Contrato, OpenAPI e cliente Dart regenerados. |
| Home | Data local ("Hoje" + data por extenso). Carregando, vazio ("Monte sua rota" com Digitar endereço e Colar lista) e erro com "Tentar de novo". Nenhuma rota é criada ao abrir. Com várias rotas, o entregador escolhe o destino (seleção anunciada ao leitor de tela). O botão "Adicionar parada" abre um menu ancorado nele, e o foco volta ao botão quando o menu fecha. O dia é atualizado quando o app volta ao primeiro plano e à meia-noite. Quando há rascunho, aparece o cartão "Endereços em conferência" (continuar ou descartar, com confirmação). |
| Digitar | Logradouro, número (ou S/N), complemento, bairro, cidade, UF, CEP e código da encomenda, montados no formato rotulado do parser (`Pedido: … \| Logradouro: … \| Número: …`). Validação no aparelho: número, UF entre as 27, CEP com 8 dígitos, cidade+UF ou CEP, código de 4 a 30 caracteres. A ajuda do CEP avisa que não há preenchimento automático. "Próximo" no número vai direto ao complemento. |
| Colar | Uma linha por endereço, contagem das linhas não vazias, área de transferência lida **só** no toque. Limites: 50.000 caracteres, 500 linhas, 300 por linha (sinalizada antes de o servidor truncar). Duplicidades são sinalizadas e nunca removidas em silêncio. |
| Conferência local | Lista editável (corrigir ou remover), "Adicionar mais", "Editar como texto" e o aviso de que verificar envia os endereços ao servidor. Nada sai do aparelho antes do toque em "Verificar endereços". |
| Verificação | `POST /imports {"source":"PASTE","text"}`: o lote existe antes da rota. Consulta `GET /imports/{id}` a 1, 2, 3, 4 e depois 5 s. Pausa em segundo plano e retoma o mesmo lote. Respostas antigas são ignoradas (época + `CancelToken`). Depois de 3 min sem terminar, mostra "Verificar de novo" em vez de girar para sempre. Linhas, paradas e encomendas aparecem separadas. Pendências por linha e bloqueios do lote vêm em português. `FAILED` → `POST /imports/{id}/geocoding/retry`. Pendências levam de volta ao texto (revisão avançada fica para o 3.2.4). |
| Confirmação | Só para lote com `readyToCommit`. Usa a rota escolhida ou cria a do dia (`POST /routes`) e associa (`POST /routes/{id}/imports/{batchId}/commit`, `onDuplicateParcel=REJECT`). Toques repetidos são bloqueados. Se a rota foi criada e a associação falhou, a nova tentativa usa a mesma rota. Depois de um timeout, o app confere antes de repetir: na criação, procura a rota nova na lista do dia; na associação, lê `committedRouteId` do lote. Trata 409 (encomenda já na rota com as linhas, lote já associado, lote não pronto), 403 de plano, 404, indisponibilidade e sessão expirada. A Home é atualizada a partir do resultado real. |
| Rascunho | Só em memória (sem persistência offline). Sobrevive à navegação, a erros e ao segundo plano. É apagado ao concluir, descartar (com confirmação), sair ou trocar de conta. |

## 2. Decisões
- **Sem fonte `MANUAL` nova:** o formulário gera a linha rotulada e envia como `PASTE`, como pede a REVIEW. O backend
  não mudou para isso.
- **Sem autocompletar de CEP:** não há fonte aprovada. O app pede o CEP completo e não consulta terceiros. A lacuna
  ficou registrada no PRD (RF-04.1) e no backlog (US-1205).
- **Correção = lote novo:** corrigir o texto e verificar de novo cria outro lote. É simples e correto, mas consome o
  limite de 20 lotes não usados (`IMPORT_LIMIT_REACHED`). Ver US-1207.
- **Commit e `POST /routes` não são idempotentes no servidor:** a reconciliação é feita no cliente e nunca repete às
  cegas. Resta um caso: se o `POST /routes` estourar o tempo e o servidor só gravar a rota **depois** da conferência, a
  nova tentativa cria uma segunda rota.

## 3. Arquivos
- `apps/mobile/lib/features/routes/{application/home_providers.dart,data/routes_repository.dart,presentation/home_screen.dart}`
- `apps/mobile/lib/features/address_entry/{domain/address_input.dart,data/imports_repository.dart,application/address_entry_controller.dart}`
- `apps/mobile/lib/features/address_entry/presentation/{address_form_screen,paste_screen,review_screen,entry_messages}.dart`
- `apps/mobile/lib/app/{router,routes}.dart`, `lib/core/network/api_failure.dart`, `lib/core/design/components/{fields,buttons}.dart`, `lib/l10n/app_pt.arb`
- Removido: `lib/features/account/session_home_screen.dart` (e `test/features/account_plan_test.dart`; o plano é coberto em Ajustes).
- Backend: `routes/application/RouteViews.java`, `routes/infra/RouteRepository.java`, `RouteIT.java`; `docs/api/{API_CONTRACTS.md,openapi.json}`; cliente gerado (`route_summary*.dart`).
- Testes: `test/features/routes/home_test.dart` (19), `test/features/address_entry/address_input_test.dart` (9),
  `test/features/address_entry/address_entry_flow_test.dart` (24), `test/support/fake_delivery_backend.dart`, e um teste novo em `test/integration/backend_contract_test.dart`.

## 4. Evidências (comandos e resultados)
| O quê | Comando | Resultado |
|---|---|---|
| Formatação | `dart format --line-length 120 --set-exit-if-changed` (pastas do CI) | 0 alterações |
| Análise | `flutter analyze` | sem problemas |
| Testes do app | `flutter test --exclude-tags backend` | **253 aprovados** |
| Contrato real | `flutter test --tags backend --dart-define=BACKEND_URL=http://localhost:8080 …` | **7 aprovados** (inclui o fluxo 3.2.1: 3 encomendas sintéticas → 1 parada, rota criada na confirmação, repetição recusada com `IMPORT_ALREADY_COMMITTED`, lista do dia com 1 parada e 3 encomendas) |
| Backend completo | `./mvnw -q -B verify` | exit 0 · **291 unitários** (2 ignorados) + **195 de integração** (4 ignorados, dependem do OSRM real) · 0 falhas |
| Build Android | `flutter build apk --debug` | ok |
| Build iOS | `flutter build ios --simulator --debug` | ok |
| E2E Android (emulador API 37) | backend local, dados sintéticos | 3 encomendas digitadas no formulário → "3 linhas · 1 parada · 3 encomendas" → "Tudo pronto" → rota criada → Home "Planejando · 1 parada · 3 encomendas"; **a rota continua lá depois de fechar e reabrir o app** |
| E2E iOS (iPhone 18 Pro) | backend local, dados sintéticos | lista colada sem CEP → lote **bloqueado** ("precisa confirmar o local") → "Corrigir no texto" com o texto preservado → linhas antigas removidas na conferência → "Tudo pronto" → rota do dia criada; **a rota continua lá depois de relançar o app**, já no dia seguinte (virada de meia-noite real) |

Capturas em `docs/handoff/evidence/ciclo-3.2.1/` (`android-02…07`, `ios-01…05`). Só dados sintéticos (códigos
`SINT-000x` num endereço público); nenhuma conta, token ou e-mail aparece nas telas.

## 5. Problemas encontrados e corrigidos neste ciclo
- O diálogo de corrigir linha descartava o controlador de texto durante a animação de saída (erro ao salvar). O
  controlador agora vive no próprio diálogo.
- "Próximo" no Número parava no interruptor S/N e fechava o teclado (achado no emulador). Agora vai ao Complemento,
  e há um teste para isso.
- Depois de criar a rota, ela passa a ser o destino escolhido e a lista do dia é recarregada.
- A mensagem da área de transferência dizia "não tem texto" também quando o iOS **negava** o acesso (visto no
  simulador, com "Colar de Outros Apps" negado). O texto agora cobre os dois casos e lembra que dá para colar direto no
  campo.

## 6. Limitações e riscos
- Casos `GROUP_NOT_CONFIRMED` e `NEEDS_REVIEW` só se resolvem corrigindo o texto até o 3.2.4 (sem escolher candidato,
  confirmar agrupamento ou pino no app).
- No iOS, o botão "Colar da área de transferência" depende da permissão do sistema "Colar de Outros Apps". Negada, o
  usuário cola direto no campo (menu do sistema).
- A prévia local mostra a linha rotulada inteira (`Pedido: … | Logradouro: …`), que é longa para leitura. Melhorar no
  3.2.4, junto da revisão.
- O parser do servidor pode ler "pacote", "pedido" ou "código" num nome de rua como rótulo de encomenda (limitação
  conhecida do 2.5).
- Cada correção cria um lote novo, e 20 lotes não usados bloqueiam novas importações (US-1207).
- Context7 não carregou nesta sessão: as APIs usadas (Flutter, Riverpod, go_router, Dio) seguiram o código já
  existente no projeto.

## 7. Pendências do PO
- Aceite da ADR-0010.
- Fonte para o autocompletar de CEP (US-1205).
- Mantidas: credenciais Google/Apple, provedor de e-mail, domínio, textos legais, licença do CNEFE.

## 8. Commits (branch `feat/home-entrada-enderecos`)
| Hash | Mensagem |
|---|---|
| `c24b821` | docs(adr): parecer do CTO na ADR-0010 e item 7 da Apple |
| `a9db0a7` | feat(routes): estado e progresso no resumo da lista de rotas |
| `35b4de3` | feat(mobile): Home do dia e entrada de endereços |
| `7bbe41f` | test(mobile): Home e entrada de endereços |
| _este_ | docs: ciclo 3.2.1 (handoff, evidências, roadmap, backlog) |

## 9. Próxima ação
Revisão do CTO e autorização de push/merge pelo PO. **Não iniciar o 3.2.2** (câmera e OCR) antes disso.
