# ADR-0010 — Sessões revogáveis, autenticação recente, exportação e exclusão de conta

- **Status:** Aceita tecnicamente pelo CTO (CTO REVIEW 011, 2026-12-17) — **aceite do PO pendente**. Validação com
  provedores reais (Google/Apple) e decisões jurídicas de privacidade continuam pendentes.
- **Data:** 2026-12-17
- **Substitui em parte:** ADR-0007 ("access token continua válido até expirar após o logout")

## Contexto

A ADR-0007 aceitou que um access token (JWT, 15 min) seguisse válido depois do logout. A CTO REVIEW 010 (1.2) pede
que logout, "sair de todos", redefinição de senha, exclusão de conta e revogação de um aparelho tenham efeito
imediato, e que conta excluída ou desativada não acesse mais nada — sem infraestrutura nova sem necessidade.
A mesma revisão pede lista de aparelhos, troca de senha, vínculo de Google/Apple, exportação e exclusão de conta.

## Decisão

1. **Sessão como entidade** (`auth_session`, V17): uma linha por login (= família de refresh tokens), com plataforma,
   rótulo do aparelho, criação, última atividade, última confirmação de identidade e revogação (motivo).
2. **Claim `sid` no access token** e um validador no decoder JWT (`SessionStatusValidator`) que, a cada requisição
   autenticada, consulta por chave primária: sessão ativa **e** `app_user.status = 'ACTIVE'`. Sem cache: revogar vale
   na próxima chamada. Token sem `sid` (emitido antes da V17) é recusado; o app renova e recebe um com `sid`.
3. **Última atividade** só é atualizada na renovação (a cada ~15 min), nunca por requisição: nenhuma escrita no
   caminho quente.
4. **Autenticação recente**: operações sensíveis (exportar, excluir, vincular/desvincular) exigem confirmação de
   identidade há no máximo `di.identity.recent-auth-window` (padrão 5 min). Login conta como confirmação;
   `POST /account/reauthenticate` (senha) ou `/reauthenticate/{provider}` (ID token novo de um provedor **vinculado**)
   renova. Sem isso: 403 `REAUTHENTICATION_REQUIRED`.
5. **Exportação** em JSON montado na hora (sem arquivo no servidor), por uma SPI da plataforma
   (`PersonalDataContributor`): cada módulo entrega a própria seção; `identity` não lê tabelas alheias. Dados de
   destinatários (terceiros) aparecem só como contagem.
6. **Exclusão**: pedido (confirmação "EXCLUIR" + identidade recente) → conta `DELETION_PENDING`, todas as sessões
   revogadas, tentativa de revogação na Apple → remoção física por `delete from app_user` (todas as tabelas do
   titular têm `ON DELETE CASCADE`) após a carência `di.identity.account-deletion.grace` (padrão 0: imediata).
   Um job (`purge-interval`, 5 min) repete remoções que falharam. Fica só `account_deletion` (id aleatório do usuário,
   datas, status, resultado da Apple; sem e-mail, sem FK). A resposta diz `COMPLETED` ou `PENDING`, nunca finge.
7. **Apple (TN3194)** — separar o **planejado** do **atual**:
   - **Planejado:** o servidor não guarda token da Apple. Ao desvincular/excluir, o app pede um
     `authorizationCode` novo e o servidor o troca (`POST /auth/token`) e revoga (`POST /auth/revoke`) na hora.
     Isso exige **implementação e testes** (cliente HTTP da Apple, JWT do cliente assinado com a chave `.p8`,
     tratamento de erros e testes com fixtures), além das credenciais do Apple Developer.
   - **Atual (3.1.4):** só existe `NotConfiguredAppleCredentialRevoker`, que devolve sempre `NOT_CONFIGURED`
     sem chamar a Apple. A exclusão segue e o app explica a revogação manual no iPhone. Ter a chave `.p8` não
     basta para ligar a revogação: o adaptador real ainda não foi escrito.

## Alternativas consideradas

- **Versão de segurança da conta no JWT** (`sv`, comparada a cada requisição): também uma consulta por requisição,
  mas só revoga "tudo de uma vez"; não dá revogação por aparelho nem a lista de sessões. Rejeitada.
- **Lista de bloqueio de `jti`** (Redis ou tabela): infraestrutura nova e cresce com o volume; rejeitada.
- **Access token de 1–2 min**: reduz a janela mas não a elimina, e multiplica renovações. Rejeitada.
- **Soft delete** como exclusão: mantém dados pessoais; insuficiente (CTO REVIEW 010, M10). Rejeitada.

## Consequências

- **Desempenho:** +1 consulta por chave primária (`auth_session` ⨝ `app_user`) por requisição autenticada, via índice
  de PK — dezenas de µs no Postgres local. Medir em carga antes do beta; se pesar, cache curto (≤ 5 s) aceitando
  essa janela, decisão a registrar.
- **Disponibilidade:** com o banco fora, requisições autenticadas falham (já falhariam no restante do fluxo).
- **Segurança:** logout, "sair de todos", redefinição/troca de senha, revogação de aparelho, desativação e
  exclusão têm efeito imediato.
- **Dados:** o recibo `account_deletion` é retenção mínima justificada (prova do atendimento ao pedido); prazo de
  guarda dele e a carência da exclusão são **decisões do PO/jurídico** (padrões técnicos provisórios).
- **Pendente fora do código:** logs e backups ainda podem conter o id da conta excluída até expirarem (política de
  retenção de logs/backups a definir — PRIVACY_BY_DESIGN §7).
