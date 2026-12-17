# ADR-0009 — Login com Google/Apple validado no servidor e recuperação de senha por token de uso único

**Status:** Proposta · 2026-12-17 (implementada no ciclo 3.1.3; aguarda revisão do CTO e aprovação do PO)

## Contexto
O PO incluiu Google Sign-In e Sign in with Apple no MVP (CTO REVIEW 008/009). A ADR-0007 mantém o backend como
autoridade das contas e sessões. Não há credenciais dos provedores nem provedor de e-mail contratado.

## Alternativas
1. **Firebase Authentication** — tira a validação do nosso lado, mas cria dependência de fornecedor, muda a
   autoridade da sessão e não foi aprovado. Rejeitada.
2. **Confiar no app** (o app manda e-mail/`sub` já verificados) — inaceitável: qualquer cliente forjaria identidades.
3. **ID token validado no servidor, sessão própria** — escolhida.

## Decisão
- O app obtém o ID token do provedor (plugins oficiais `google_sign_in` 7.2 e `sign_in_with_apple` 8.2) e o troca
  em `POST /api/v1/auth/federated/{google|apple}` pela sessão do TryDrive (mesmos tokens da ADR-0007).
- O servidor valida: assinatura RS256 com o JWKS oficial (URL fixa no código), emissor (fixo), audiência (client IDs
  configurados por variável de ambiente), `exp`/`nbf`, `sub` presente. Sem client ID, o provedor fica desligado (503)
  e o app esconde o botão. Testes trocam só a origem das chaves, numa subclasse que existe apenas no código de teste.
- **Replay:** cada ID token só pode ser trocado uma vez (hash em `federated_token_use` até vencer). Apple: nonce de
  uso único emitido pelo servidor (`/federated/nonce`); o app manda o SHA-256 dele à Apple e o original ao servidor.
  Google: o plugin só aceita nonce em `initialize`, chamado uma vez por execução do app — o nonce é opcional e a
  proteção vem do uso único do token (limitação registrada).
- Conta achada por `(provider, sub)` em `external_identity`, nunca por e-mail. Conta nova só com e-mail verificado
  pelo provedor (o e-mail privado da Apple é aceito e marcado). **E-mail já cadastrado não é vinculado
  automaticamente** (409 `FEDERATED_ACCOUNT_EXISTS`): vincular exige provar posse da conta (entrar com senha) —
  fluxo do ciclo 3.1.4.
- Conta criada por login social não tem senha (`password_hash` anulável); login com senha nela responde como
  credencial inválida, no mesmo tempo da conta inexistente. A recuperação de senha permite definir uma.
- **Recuperação de senha:** token opaco de 256 bits por e-mail, só o hash no banco, uso único, 30 min, pedido novo
  invalida os anteriores, redefinição revoga todas as sessões. Resposta 202 igual para qualquer e-mail. E-mail por
  porta: em dev grava em arquivo local; sem provedor (produção hoje) responde 503 e não finge envio.

## Consequências
- Migrations V15 e V16. Dois novos dados pessoais tratados: `sub` do provedor e indicação de e-mail privado
  (PRIVACY_BY_DESIGN.md).
- Pendências do PO: conta Apple Developer (bundle ID, capability), projeto Google Cloud (client IDs Android/iOS/Web),
  provedor de e-mail transacional, domínio para App Links/Universal Links do link de recuperação.
- Futuro: exclusão de conta, desvincular identidade, revogar token na Apple (`/auth/revoke`) ao excluir conta.
