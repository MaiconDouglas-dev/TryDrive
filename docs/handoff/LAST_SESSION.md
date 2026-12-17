# HANDOFF — CHATGPT CTO · ciclo 3.1.2

_Sessão de 2026-12-17 · Branch `feat/design-system-navigation` (a partir de `13c6652`) · **sem push** (aguarda PO).
Handoff anterior: `SESSION_2026-12-17_FASE3_CICLO3_1_1.md`._

**Projeto:** Delivery Intelligence / TryDrive (nomes provisórios).

**Fase atual:** Fase 3 — Mobile MVP, ciclo **3.1.2 — Design System, Initialization & Navigation** (CTO REVIEW 008).

**Objetivo da sessão:** design system, splash nativa, estados de abertura, navegação, correções P1 de sessão,
responsividade/acessibilidade, metas de performance, Privacy by Design e o novo cronograma da Fase 3.

## 1. Resumo da implementação
- **Sessão (P1):** `TokenStore` passou a ter **geração**. Login (`start`) e logout (`clear`) abrem uma geração nova;
  renovar (`rotate`) e expirar (`clearIfCurrent`) só valem na geração em que começaram. Cada pedido protegido leva a
  geração em que saiu; repetição numa geração diferente é cancelada (`SessionChangedException`).
- **Design system** (`lib/core/design`): tokens, temas claro/escuro, 14 componentes, catálogo de dev.
- **Abertura:** splash nativa (Android: `launch_background` até o 11 e API oficial do 12+; iOS por storyboard) e primeiro frame idêntico.
  `AppSession`: `initializing → unauthenticated | authenticated | failed`, `expired` quando o servidor recusa a
  renovação. Só lê o armazenamento seguro: **nenhuma chamada de rede** decide a abertura.
- **Navegação:** go_router 18.2.1; `redirectFor` puro; logout com `go` limpa o histórico; dev só em dev e fora de release.
- **Telas:** entrada (marca, proposta, aviso de sessão expirada) e destino provisório com sessão (só "Sair da conta")
  até a Home do 3.2.1. Nenhuma tela vazia de funcionalidade futura.

## 2. Decisões arquiteturais
- **go_router** em vez de Navigator manual: redirecionamento declarativo, deep links futuros, `refreshListenable`.
  Versão e API conferidas no código-fonte do pacote instalado (go_router 18.2.1 depende de `material_ui`/`cupertino_ui`, já usados).
- **Material 3 com `ThemeExtension`**, um visual nas duas plataformas, comportamento nativo (diálogo adaptativo,
  transições e gestos nativos). Sem tema Cupertino separado: dobraria a manutenção sem ganho para o usuário.
- **Fonte do sistema** (nenhum arquivo de fonte distribuído).
- **Splash sem dependência nova** (nada de `flutter_native_splash`): recursos nativos escritos à mão; a imagem do iOS
  é gerada pelo próprio desenho da marca (`tool/render_brand_mark_test.dart`).
- **Logout:** apaga local primeiro (funciona sem sinal) e revoga no servidor em seguida, sem bloquear.
- **Cores do tema claro ajustadas** por contraste (sucesso/aviso/erro e texto de destaque oliva); verde-limão só
  como fundo com texto escuro (14,7:1). Detalhe em `DESIGN_SYSTEM.md` §2.

## 3. Componentes
`TdPrimaryButton`, `TdSecondaryButton`, `TdTextButton`, `TdIconButton`, `TdTextField`, `TdPasswordField`,
`TdGroupedSection`, `TdSettingsTile`, `TdScreenHeader`, `TdLoadingIndicator`, `TdInlineMessage`, `TdErrorView`,
`showTdConfirmDialog`, `showTdBottomSheet` (+ `TdBrandMark`). Estados: normal, pressionado, desabilitado, carregando,
erro, foco.

## 4. Problemas reproduzidos e corrigidos
| # | Problema | Prova antes da correção | Correção |
|---|---|---|---|
| A1 | Refresh em andamento + logout ⇒ tokens regravados | teste falhou contra o código antigo | `rotate` só na mesma geração |
| A2 | Refresh recusado de sessão antiga apagava a sessão nova | falhou (`access-b` esperado, veio null) | `clearIfCurrent(geração)` |
| B1 | 401 da conta A repetido com o token de B | falhou (pedido saiu com token de B) | repetição só na mesma geração |
| B2 | Falha transitória de A repetida após trocar para B | falhou | `onRequest` rejeita geração diferente |
| — | Refresh único na mesma sessão | já passava; mantido | — |
| V1 | Estouro de layout em 320 pt e com texto 2x (linha de configuração e linha de ações) | 8 testes de largura falharam | valor flexível (≤ 45%), `Wrap` |
| V2 | Fundo da lista escondia o efeito de toque | asserção do Flutter | superfície `Material` |
| V3 | Carregamento quase invisível no claro; valor da lista em texto minúsculo | vistos nas capturas reais | trilho visível; corpo 17 |

## 5. Desempenho
Estratégias: abertura sem rede e sem atraso; estado lido só do armazenamento seguro; nada de mapa/OCR carregado;
`const` e reconstruções localizadas (Riverpod `watch` por tela); transições nativas de 150–300 ms, zero com movimento
reduzido; uma única dependência nova (go_router).

**Medido (emulador Android 17 arm64 no Mac, build profile — não é aparelho físico):**
| Medida | Resultado | Meta |
|---|---|---|
| Motor → primeiro frame desenhado (`--trace-startup`, 3 execuções) | 234–267 ms | — |
| Abertura a frio até a primeira janela (`am start -W`, 6 execuções) | 630–954 ms | ≤ 2 s |
| Reabertura (app em segundo plano, 5 execuções) | 85–289 ms | ≤ 500 ms |

Não medidos: FPS/120 Hz, iOS, aparelho físico (ficam para o 3.6 e o beta). Metas não são resultados.

## 6. Privacidade
`docs/security/PRIVACY_BY_DESIGN.md`: princípios permanentes, regras de produto (permissões no uso, OCR local, sem foto
guardada, sem CPF, sem analytics), inventário preliminar com retenção proposta, exclusão/exportação, fluxo do titular,
pontos jurídicos. Regras também no `CLAUDE.md`. Não declara conformidade jurídica.

## 7. Arquivos
- **Criados (app):** `lib/core/design/` (tokens, theme, design, 8 arquivos de componentes), `lib/core/session/app_session.dart`,
  `lib/app/router.dart`, `routes.dart`, `lib/features/{start,welcome,account,dev_tools}/`, recursos de splash Android
  (`brand_mark.xml`, `splash_icon.xml`, `values*/colors.xml`, `values-v31`, `values-night-v31`), cor `LaunchBackground` no
  iOS, `tool/render_brand_mark_test.dart`, testes `test/design/*`, `test/app/navigation_test.dart`,
  `test/core/session/session_switch_test.dart`, `test/support/{app,design}_harness.dart`, goldens.
- **Modificados (app):** `token_store.dart`, `auth_interceptor.dart`, `api_providers.dart`, `app.dart`, `app_config.dart`,
  `app_pt.arb`, `pubspec.yaml/lock`, splash Android/iOS, `dart_test.yaml`, testes existentes adaptados.
- **CI:** `mobile-ci.yml` (formata `lib/core/design` e `tool`; exclui `golden` no Linux).
- **Docs:** `DESIGN_SYSTEM.md` e `PRIVACY_BY_DESIGN.md` (novos); `CLAUDE.md`, `README.md`, `ROADMAP.md`, `BACKLOG.md`,
  `PROJECT_CONTEXT.md`, `MOBILE_IMPLEMENTATION_PLAN.md`, `PRD.md`, `CHANGELOG.md`, `apps/mobile/README.md`;
  capturas em `docs/handoff/evidence/ciclo-3.1.2/`.
- **Backend:** nenhuma alteração.

## 8. Testes e builds
| Verificação | Resultado |
|---|---|
| `dart format` (pastas do CI) | sem diferenças |
| `flutter analyze` | sem problemas |
| `flutter test --exclude-tags backend` | **101 aprovados** (99 no conjunto do CI, sem goldens) |
| Regressão de sessão (`session_switch_test`) | 5/5 (4 falhavam no código antigo) |
| Navegação (`navigation_test`) | todo estado × caminho sem laço; logout, expirada, falha, produção sem dev, voltar do Android |
| Acessibilidade | área de toque Android/iOS, rótulos, contraste de texto, nos dois temas |
| Responsividade | 320/360/375/390/412/430 pt × texto 1x e 2x, catálogo e entrada sem estouro; teclado aberto |
| Goldens (macOS) | catálogo claro e escuro |
| Contra o backend real (`--tags backend`) | 3/3 com a sessão nova |
| Build Android debug e profile | ✅ (instalado e usado no emulador) |
| Build iOS simulador debug | ✅ (iPhone 18 Pro e 18 Pro Max, iOS 27.3) |
| Maven verify | não rodado: backend sem alteração neste ciclo |

## 9. Capturas reais (`docs/handoff/evidence/ciclo-3.1.2/`)
Android: splash escura e clara, entrada escura, catálogo claro e escuro (4 quadros cada), tela de 320 pt (entrada e
botões), painel inferior, diálogo. iOS: splash escura e clara, entrada escura, catálogo claro, iPhone 18 Pro Max (tela
grande). Estados de erro e carregamento aparecem no catálogo. Verificados também: gesto de voltar do iOS e botão
voltar do Android. Todas de emulador/simulador.

## 10. Pendências e limitações
- **A imagem de referência visual citada na revisão não chegou à sessão**; segui a especificação em texto.
- Login, cadastro, recuperação, Apple e Google: 3.1.3. A entrada ainda não tem botões de login.
- A tela "Sessão ativa" é provisória até a Home (3.2.1).
- Restaurar a última rota em andamento depende do banco local (3.4).
- Desempenho em aparelho físico, FPS e iOS não medidos.
- Goldens só no macOS (CI exclui).
- Licença comercial do CNEFE continua bloqueando produção.

## 11. Commits (locais, sem push)
`c7ddb8c` fix(mobile) sessão · `291bc54` feat(mobile) design system · `61015ac` feat(mobile) splash/estados/navegação ·
`4308716` ci(mobile) · `b946d3a` fix(mobile) ajustes das capturas · `docs(mobile): ciclo 3.1.2…` (este).

## 12. Prontidão para o 3.1.3
Pronto: componentes de formulário (campo, senha, botões com carregamento, mensagens de erro), `AppSession.signedIn`,
redirecionamento pós-login, tratamento de sessão expirada e cliente gerado de `auth`. Para Apple e Google faltam
decisões do PO: conta Apple Developer (Sign in with Apple exige), projeto no Google Cloud/Firebase (client IDs) e
contrato de backend para validar o token do provedor (endpoint novo, não existe hoje).

**Decisões pendentes (PO/CTO):** aprovar o 3.1.2 e o push; enviar a imagem de referência; contas Apple Developer e
Google para o login social; prazos de retenção da `PRIVACY_BY_DESIGN.md` §3 (jurídico).

**Próxima etapa sugerida:** revisão do CTO; depois 3.1.3 (sem avançar automaticamente).

**MCPs utilizados:** simulador iOS (capturas, toques e gesto de voltar). APIs de go_router e Riverpod conferidas no código-fonte dos pacotes instalados; REA não foi necessário neste ciclo.
