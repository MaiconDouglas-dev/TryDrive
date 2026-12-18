# HANDOFF — CHATGPT CTO · ciclo 3.1.4

_Sessão de 2026-12-17 · Branch `feat/settings-privacy` (a partir de `81a8b8e`, a `main` com o 3.1.3) · **sem push**
(aguarda PO). Handoff anterior: `SESSION_2026-12-17_FASE3_CICLO3_1_3.md`._

**Projeto:** Delivery Intelligence / TryDrive (nomes provisórios).

**Fase atual:** Fase 3 — Mobile MVP, ciclo **3.1.4 — Settings, Security & Privacy** (CTO REVIEW 010).

**Objetivo da sessão:** correções da revisão (logout persistente, revogação imediata, textos de recuperação),
Ajustes, preferências, conta, sessões, métodos de acesso, privacidade, exportação e exclusão real de conta.

## 1. Resumo das alterações

- **Interações** — O botão principal responde à pressão e os botões exibem a espera no próprio controle.
  As demais interações ficam nos ciclos dos fluxos correspondentes, conforme o [design system](../architecture/DESIGN_SYSTEM.md#quando-usar-movimento).
- **Aparência (ajuste do PO)** — O app abre em modo claro para uso diurno, inclusive em celulares no modo
  escuro. Ajustes → Aparência mantém as três opções e respeita o tema salvo no aparelho.

- **Backend (identity + platform):** sessões com id (`auth_session`, claim `sid`) que derrubam o access token na
  hora; 12 endpoints em `/api/v1/account` (conta, reautenticação, troca de senha, sessões, métodos de acesso,
  exportação, exclusão); SPI `PersonalDataContributor` para cada módulo entregar os próprios dados na exportação;
  exclusão idempotente com recibo sem e-mail e job de purga. Migration **V17**. **ADR-0010** (Proposta).
- **Mobile:** tela de **Ajustes** (Conta, Preferências, Privacidade, Sobre, Sair) e as telas de Minha conta,
  Segurança e sessões, Métodos de acesso, Aparência, Aplicativo de navegação, Sons e vibrações, Centro de
  privacidade, Exportar meus dados e Excluir conta. Reautenticação em folha, só quando o servidor pede (403).
- **Design:** borda de campo mais leve (`fieldOutline`), botão destrutivo, `TdChoiceTile`/`TdSwitchTile`, feedback
  tátil opcional, ferramentas de desenvolvimento fora do login (agora em Ajustes, só em dev). Nenhuma imagem de
  referência foi fornecida; nada foi copiado de outros apps.
- **Contrato:** OpenAPI e cliente Dart regenerados; o cliente gerado não quebra mais com enum `null` (ver §2).

## 2. Correções reproduzidas e implementadas

| Achado | Reprodução (teste falhando antes) | Correção |
|---|---|---|
| 1.1 Logout podia "voltar" depois de falha do armazenamento seguro | `logout_persistence_test`: falha ao apagar + logout offline + nova instância → sessão antiga restaurada | Marcador de logout gravado **antes** da limpeza bloqueia a restauração até a limpeza ser confirmada; com falha persistente o app avisa e não declara logout concluído |
| 1.2 Access token continuava válido até expirar | `AccountIT`: logout, logout-all, troca/redefinição de senha, exclusão, encerrar aparelho → token antigo ainda 200 | `auth_session` + `sid`; validador consulta a sessão por PK a cada requisição (sem cache); token sem `sid` recusado |
| 1.3 Textos de recuperação prometiam e-mail e prazo fixo | revisão de texto + teste de widget | Instruções de uso do código, sem prazo fixo; o adaptador de dev não finge envio |
| **Novo:** cliente Dart quebrava com `"platform": null` | teste de contrato contra o backend real (§7) — sessão aberta sem plataforma (curl, versões antigas do app) derrubava a lista de sessões | O swagger_parser checa `null` em objetos e datas, mas não em enums (47 pontos: perfil, paradas, encomendas…). `tool/patch_nullable_enums.dart` (determinístico, idempotente) roda no `generate_api.sh` e no CI. Primeira tentativa — omitir `null` no servidor (`non_null`) — quebrou 9 testes que fixam o contrato `null` explícito; foi revertida. Regressão: `nullable_enum_test` |
| **Novo:** escolha única não anunciava "selecionado" ao leitor de tela | teste de semântica | `selected` no próprio `ListTile` |
| **Novo:** em 320 pt títulos quebravam no meio da palavra ("Aparê/ncia") | captura real no emulador (12a) | o valor desce para baixo do título quando os dois não cabem (mede o texto real, respeita texto ampliado) + teste |
| **Novo (simulador):** e-mail cortado, data sem ano, nome do aparelho ignorado, aviso do EXCLUIR que não sumia ao corrigir | capturas reais | corrigidos, com testes |

## 3. Decisões arquiteturais

- **ADR-0010 (Proposta, precisa do aceite do CTO):** sessão revogável no banco, em vez de blocklist de `jti`, versão
  de segurança da conta ou tokens curtíssimos. Custo: 1 consulta por PK por requisição; `last_seen` só no refresh.
- Autenticação recente: janela de 5 min (`di.identity.recent-auth-window`) → 403 `REAUTHENTICATION_REQUIRED`.
- Exportação `trydrive.personal-data-export` v1: dados do titular; de destinatários **só contagens**. Sem senha, hash,
  tokens, credenciais de provedor ou dados de outras contas.
- Exclusão: conta bloqueada (`DELETION_PENDING`), sessões revogadas, `app_user` apagado em cascata; carência padrão 0
  (configurável), purga a cada 5 min; recibo `account_deletion` sem FK e sem e-mail; resposta honesta `COMPLETED` ou
  `PENDING`.
- Apple (TN3194): revogação usa um `authorizationCode` novo; sem `.p8` configurado o servidor responde
  `NOT_CONFIGURED` e **a exclusão segue** (não é bloqueada por isso).
- Preferências do **aparelho** (tema, vibração) em `shared_preferences`; da **conta** (nome, app de navegação) via `/me`.
- Contrato inalterado (`null` explícito); a correção do enum nulo fica no cliente gerado (pós-processamento).
- ADR-0009 marcada como aceita tecnicamente (CTO REVIEW 010).

## 4. Funcionalidades disponíveis (testadas de ponta a ponta)

Ajustes; Minha conta (nome de exibição, e-mail, plano, data de criação); troca de senha com reautenticação;
sessões por aparelho (encerrar uma, as outras ou todas); aparência (claro/escuro/sistema, aplicada na hora);
aplicativo de navegação (Waze, Google Maps, Apple Maps só no iOS — só a preferência; abrir o app é o ciclo 3.4);
vibração; Centro de privacidade; exportação JSON pela folha de compartilhamento; **exclusão real** de conta
sintética no emulador (conta some do banco, recibo `COMPLETED` sem e-mail, app volta ao login com aviso).

## 5. Dependentes de configuração (código pronto, desligado)

Vincular/desvincular **Google** (client IDs) e **Apple** (Apple Developer), e-mail de recuperação real
(provedor + domínio) e links de Termos e Política (ocultos até existirem).

**Pendente de implementação** — A revogação da credencial Apple no servidor ainda devolve `NOT_CONFIGURED`.
Além da chave `.p8`, Team ID e Key ID, falta implementar e testar a integração com a Apple.
Nenhuma conta externa foi criada; nenhum custo.

## 6. Mudanças no banco

**V17** `account_sessions_and_deletion`: tabela `auth_session` (id, usuário, rótulo, plataforma, criada, última
atividade, revogada); `refresh_token.session_id`; status `DELETION_PENDING` em `app_user`; tabela `account_deletion`
(recibo sem FK nem e-mail); FKs de dados do titular com `ON DELETE CASCADE`. Nenhuma migration antiga alterada.
Detalhes: `docs/architecture/DATA_MODEL.md` §8.

## 7. Testes executados

| Suíte | Resultado |
|---|---|
| Backend `./mvnw verify` (completo, código final) | **exit 0**: 291 unitários (0 falhas, 2 ignorados: sondas opt-in do OR-Tools) + 195 de integração (0 falhas, 4 ignorados: OSRM real) |
| Flutter `flutter test --exclude-tags backend` (unit, widget, navegação, a11y, responsividade 320–430 pt com texto 2.0x, goldens) | **192 aprovados** (CI roda 186: sem os 6 goldens, que dependem do macOS) |
| Flutter contra backend local (`--tags backend`) | **6/6** (5 anteriores + o novo do 3.1.4) |
| `dart format` / `dart analyze` | 0 alterados / sem problemas |

Novos testes no ciclo: `AccountIT` (15), `nullable_enum_test`, `AccountDeletionGraceIT`, varredura BOLA com os 12
endpoints novos classificados, `LogPrivacyIT`, `logout_persistence_test`, `settings_test` (28), componentes
(seleção anunciada, botão destrutivo, valor em tela estreita), goldens de Ajustes claro/escuro, contrato real 3.1.4
(sessões por aparelho, revogação imediata, exportação sem segredos, exclusão real).

## 8. Builds

`flutter build apk --debug` ✅ · `flutter build ios --simulator --debug` ✅ (depois das últimas mudanças).

## 9. Evidências visuais (`docs/handoff/evidence/ciclo-3.1.4/`, iPhone 18 Pro simulador e emulador Android, backend local, contas sintéticas)

01/02 Ajustes escuro/claro (02b Android) · 03 Minha conta · 04 Segurança e sessões (2 aparelhos) · 05 Métodos de
acesso · 06 Preferências (navegação) · 07 Seleção de tema · 08 Centro de privacidade · 09 Exportação (09b
reautenticação pedida pelo servidor, 09c folha de compartilhamento com o JSON real) · 10 Confirmação de exclusão
(10a consequências, 10b Android, 10c exclusão concluída) · 11 Estados de erro (senha errada; 11b confirmação
inválida) · 12 Tela compacta 320 pt (12a antes da correção).

## 10. Limitações técnicas

- Revogação imediata custa 1 consulta por requisição (medir sob carga antes do beta; cache curto é opção futura).
- Sem `device_info_plus`: o rótulo do aparelho é a plataforma; o nome real do aparelho ficou de fora de propósito.
- Exclusão com carência > 0 depende do job de purga (testado em `AccountDeletionGraceIT`); backups e logs não são
  reescritos — política de retenção pendente.
- Login social, revogação Apple e e-mail real não foram testados com provedores reais (sem credenciais).

## 11. Pendências jurídicas (não decididas por engenharia)

Carência da exclusão (hoje 0); prazo de guarda do recibo; retenção de logs/backups com o id da conta excluída;
incluir ou não na exportação dados de destinatários e eventos com posição; termos de uso e política de privacidade;
bases legais e papéis (controlador/operador). O app **não** declara conformidade com a LGPD. Lista completa:
`docs/security/PRIVACY_BY_DESIGN.md` §7.

## 12. Commits (branch `feat/settings-privacy`)

| Commit | O quê |
|---|---|
| `3839eef` | feat(identity): sessões revogáveis, conta, exportação e exclusão (ADR-0010) |
| `7e91249` | chore(api): OpenAPI e cliente Dart regenerados |
| `188400f` | fix(mobile): logout persistente mesmo com falha do armazenamento seguro |
| `1d202aa` | feat(mobile): ajustes do design system e preferências do aparelho |
| `805b604` | feat(mobile): tela de Ajustes, conta, sessões, métodos de acesso e privacidade |
| `3a78209` | fix(mobile): cliente gerado não quebra com enum null vindo do servidor |
| (este) | docs: ciclo 3.1.4 — ADR-0010, contratos, privacidade, evidências e handoff |

## 13. Prontidão para o ciclo 3.2.1

Pronto para revisão. Antes do 3.2.1: aceite da ADR-0010 pelo CTO; decisões jurídicas da §11 (não bloqueiam o
3.2.1); credenciais Google/Apple quando o PO decidir. Nada do 3.2.1 foi iniciado.
