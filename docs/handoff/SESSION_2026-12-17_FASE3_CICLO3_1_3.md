# HANDOFF — CHATGPT CTO · ciclo 3.1.3

_Sessão de 2026-12-17 · Branch `feat/auth-account` (a partir de `e5e4f25`) · **sem push** (aguarda PO).
Handoff anterior: `SESSION_2026-12-17_FASE3_CICLO3_1_2.md`._

**Projeto:** Delivery Intelligence / TryDrive (nomes provisórios).

**Fase atual:** Fase 3 — Mobile MVP, ciclo **3.1.3 — Authentication & Account Foundation** (CTO REVIEW 009).

**Objetivo da sessão:** consistência do par de tokens, respostas de sessão antiga, login, cadastro, recuperação de
senha, Google e Apple validados no servidor, privacidade, contrato e validação real.

## 1. Resumo da implementação
| Subciclo | Entrega | Commit |
|---|---|---|
| A | Par de tokens num registro único `session.v1`; cache só muda depois de gravar; resposta de sessão antiga descartada; pedidos em voo cancelados no logout; `sessionGenerationProvider` | `c6e68bf` |
| C (backend) | `/auth/password/forgot` e `/reset`: token opaco de 256 bits, só hash no banco, uso único, 30 min, limite por conta e IP, revoga todas as sessões; e-mail por porta (dev = arquivo; sem provedor = 503) | `26dd0b9` |
| D (backend) | `/auth/federated/{nonce,google,apple}`: ID token validado no servidor, uso único, nonce Apple, conta por `(provedor, sub)`, sem vínculo automático por e-mail; contrato e cliente Dart regenerados | `2455ceb` |
| B, C, D (app) | Entrar, criar conta (entra sozinha), esqueci a senha, nova senha (`?token=` ou código colado); Google/Apple só com configuração | `195c263` |
| E | Início provisório mostra o plano (`GET /me/entitlements`): primeira chamada protegida, prova "sessão expirada" de ponta a ponta; testes reais | `ae8fa6c` |

## 2. Decisões arquiteturais
- **ADR-0009 (proposta):** ID token do provedor trocado pela sessão própria do TryDrive; sem Firebase. JWKS e emissor
  fixos no código, audiência por variável de ambiente; sem client ID o provedor fica desligado (503) e o botão some.
- **Replay:** uso único do ID token (hash em `federated_token_use`) nos dois provedores. Apple: nonce de uso único
  emitido pelo servidor. Google: o plugin 7.x só aceita nonce em `initialize` (uma vez por execução), então o nonce é
  opcional e a proteção é o uso único — limitação registrada.
- **E-mail igual não vincula** (409 `FEDERATED_ACCOUNT_EXISTS`); vincular exige provar a posse (3.1.4).
- Conta só social não tem senha (`password_hash` anulável); login com senha nela = `INVALID_CREDENTIALS`, no mesmo
  tempo de conta inexistente.
- **Login automático depois do cadastro** com as credenciais digitadas (o contrato não devolve tokens; nada novo).
- **Link de recuperação:** esquema próprio não registrado no app (pode ser capturado por outro app); o usuário cola o
  código até haver domínio para App Links/Universal Links.
- Riverpod 3 tem repetição automática; desligada no provider do plano (repetições ficam no Dio, limitadas).
- Migrations novas: V15 (`password_reset_token`, motivo `PASSWORD_RESET`) e V16 (`external_identity`,
  `federated_nonce`, `federated_token_use`, `password_hash` anulável). Nenhuma migration antiga alterada.

## 3. Cenários de segurança corrigidos (testes escritos antes, falhando no código antigo)
- Falha na 1ª ou 2ª escrita do par (login, troca de conta, renovação), registro corrompido/incompleto/de versão
  desconhecida, migração das chaves antigas, apagar com falha no logout: nunca sobra sessão misturada ou restaurável
  (12 testes falharam antes).
- Renovação que não pôde ser salva encerra a sessão como expirada; não derruba uma sessão B iniciada no meio.
- Resposta 200, 401 ou 500 da conta A depois do login de B é descartada; logout cancela pedidos em voo; pedido
  público não é afetado (4 testes falharam antes). Dados exibidos por conta (`currentPlanProvider`) relidos na troca.

## 4. Testes executados
| Conjunto | Resultado |
|---|---|
| `./mvnw -B verify` completo | **287 unitários + 179 de integração, 0 falhas** (4 ignorados: OSRM real) |
| Novos ITs | `FederatedLoginIT` 7, `FederatedUnavailableIT` 1, `PasswordResetIT` 7, `PasswordResetUnavailableIT` 1; `ApiSecuritySweepIT` e `OpenApiExportIT` atualizados |
| `flutter analyze` / `dart format` (caminhos do CI) | limpo / 0 alterados |
| `flutter test --exclude-tags backend` | **150 aprovados** (146 no CI + 4 goldens) |
| App contra backend local (`--tags backend`) | **5/5**: refresh rotativo, `/me` sem parâmetro, servidor fora do ar, **recuperação completa** (e-mail local, token de uso único, senha e refresh antigos recusados), login social desligado (503) |
| Logs | backend sem e-mail, senha, ID token nem código de redefinição (busca no log da execução) |

Autenticação real com Google/Apple **não** foi testada (sem credenciais): só com chaves geradas no teste (backend) e
provedor falso (app). Larguras 320–430 com texto 1x/2x, claro/escuro e teclado aberto: testes de widget nas 4 telas.

## 5. Builds
Android debug (APK) ✅ · iOS simulador ✅ (Swift Package Manager trouxe GoogleSignIn 10.1, AppAuth, GTMAppAuth, App
Check — dependências oficiais do plugin; `Package.resolved` versionado).

## 6. Capturas reais (`docs/handoff/evidence/ciclo-3.1.3/`, emulador Android 17 e iPhone 18 Pro simulador, backend local)
`android-login-dark`, `android-login-light`, `android-register`, `android-forgot`, `android-forgot-sent`,
`android-reset`, `android-reset-done`, `android-credential-error` (401 real), `android-session-expired` (sessões
revogadas no banco local + reinício do backend), `android-compact-320-keyboard`, `android-home-signed-in`,
`ios-login-dark`. Conta sintética `@example.test`.

## 7. Integrações realmente funcionais
E-mail/senha, cadastro, sessão, renovação, expiração e recuperação de senha (com o adaptador de e-mail de
**desenvolvimento**, que grava o e-mail em arquivo — não é envio real).

## 8. Dependentes de credenciais (código pronto, desligado)
Google (client IDs Web/Android/iOS), Apple (conta Developer + capability), provedor de e-mail transacional, domínio
para links. Passo a passo: `docs/architecture/MOBILE_IMPLEMENTATION_PLAN.md` §10.3.

## 9. Pendências e limitações
- Imagem de referência das 8 telas **ainda não chegou**: o único candidato na máquina é um mockup de terceiros de
  outro produto; não foi copiado (DESIGN_SYSTEM.md).
- Apple no Android não oferecido (exige fluxo web + callback). Vincular/desvincular provedores e excluir conta: 3.1.4.
- Rate limit em memória (uma instância), como antes. FPS e iOS sem medição nova.

## 10. Banco de dados
V15 e V16 (ver §2). Rotina diária `IdentityRetentionJob` apaga tokens de redefinição, nonces e hashes de ID token vencidos.

## 11. Commits
`c6e68bf`, `26dd0b9`, `2455ceb`, `195c263`, `ae8fa6c` e o commit de documentação. Sem push.

## 12. Prontidão para o 3.1.4
Pronto: sessão confiável, conta por e-mail completa, base de identidade externa. Para fechar o login social em produção
faltam só as credenciais e o provedor de e-mail (PO). **Decisões pendentes:** aprovar a ADR-0009; escolher o provedor
de e-mail e o domínio; criar as contas Apple Developer e Google Cloud.

**Próxima etapa sugerida:** 3.1.4 (configurações, sessões, privacidade, vincular provedores, excluir conta) — só após
revisão do CTO.
