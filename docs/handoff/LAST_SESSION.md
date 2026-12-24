# HANDOFF — CHATGPT CTO · CTO REVIEW US-1218-R1

_Sessão de 2026-12-24 · branch local `test/us-1218-confirmacao-tardia`, sobre `9e40982` (base `c811b04`) · **sem push,
PR nem merge**. Só testes e documentação: produção, API, app, OpenAPI, banco, segurança e dependências não mudaram. A
investigação original está em `SESSION_2026-12-24_US_1218.md`. **A US-1218 continua aberta e P0.**_

## 1. A espera de B por A agora é comprovada

O achado procede: nos dois testes, B podia começar só depois do `COMMIT` de A. Agora o portão de A só abre quando o
PostgreSQL informa que a conexão de B espera por uma trava (`wait_event_type = 'Lock'`) e que A está em
`pg_blocking_pids(B)`. O PID de cada um é lido na própria transação. O laço consulta o banco sem `sleep`; o prazo de 20 s
só faz o teste falhar.

| Teste | Comando de B parado na trava de A | Desfecho |
|---|---|---|
| `editingTheSameBatchDuringTheWindowIsRefused` | `update import_batch set … where id=? and version=?` | A 200; B 409 `VERSION_CONFLICT`; 2 paradas e 4 encomendas |
| `lockingTheBatchRowWaitsForTheAttemptInProgress` | `select … from import_batch … for update` | A 200; B recebe a rota de A, sem alterar o lote |

- **Ponto real da recusa da edição:** ela lê V, passa pela regra e para ao gravar o lote. Quando A efetiva, perde pelo
  `@Version`. Uma edição feita depois do fim de A é recusada por outra regra, `IMPORT_ALREADY_COMMITTED`. O teste antigo
  aceitava qualquer 409; o novo distingue os dois.
- **Controle negativo:** abrindo o portão antes da disputa, numa cópia temporária, os dois testes falham.

## 2. Ensaio da recuperação com versão esperada (SQL de teste)

| Situação | Resultado |
|---|---|
| Aberto, em V | `NOT_APPLIED`, avança para V+1 |
| Repetida com V depois de perder a resposta | `NOT_APPLIED`, V+1 preservada |
| Repetida enquanto uma confirmação que já leu V+1 está em curso | a confirmação conclui: 200, 4 encomendas |
| Repetida depois de confirmado | `COMMITTED` com a rota |
| Versão futura | `VERSION_CONFLICT`, linha do lote idêntica |
| Confirmação atrasada, sem versão | **ainda aceita**: defeito atual, mantido visível |

## 3. ADR-0011

Registra a alternativa A com aprovação técnica e as condições da revisão: escopo por versão, limites da chave, códigos,
prazo de 1.000 ms, registros antigos, regra do app e reinício. Uma tabela separa o que foi provado nos endpoints, o que é
só ensaio em SQL e o que falta provar. A aprovação do PO segue pendente.

## Validação

| Verificação | Resultado |
|---|---|
| `LateCommitIT` na versão final | 15 aprovados (eram 13), em duas execuções direcionadas e de novo na suíte completa |
| `./mvnw verify` | 287 unitários e 210 de integração aprovados (eram 208), nenhuma falha; 4 pulados (`OsrmContractIT`, exige o OSRM real) |
| App | não executado: nada mudou nele |

## Limites

- A recuperação é SQL de teste. JPA, autenticação, tratamento do `55P03` e versão recebida só se provam na implementação.
- Sem queda real de processo, fluxo ponta a ponta nem CI desta branch.
- Dois lotes independentes com a mesma lista continuam podendo duplicar entregas.

## Decisões necessárias

- **CTO:** revisar este fechamento.
- **PO:** autorizar contrato, migração e implementação da ADR-0011; exigir versão e chave desde a primeira entrega;
  decidir o que guardar no aparelho para sobreviver ao reinício durante a dúvida (antes do piloto); push e merge.

## Próxima ação

Revisão do CTO e decisão do PO. Implementação, 014-B e 3.3 não foram iniciadas.

Commits: `bc4584d` testes · documentação em seguida.
