# ADR-0011 — Confirmação do lote vinculada à versão revisada, com recuperação que encerra a tentativa

- **Status:** **Proposta** — aguarda avaliação do CTO e aprovação do PO (muda contrato e banco). Nada foi implementado.
- **Data:** 2026-12-24
- **Origem:** US-1218 (CTO REVIEW 014-A e investigação US-1218)
- **Evidência:** `services/backend/src/test/java/br/dev/deliveryintelligence/routes/api/LateCommitIT.java`

## Contexto

`POST /routes/{id}/imports/{batchId}/commit` recebe rota, lote e política de duplicidade. Não diz que versão a pessoa
revisou nem qual tentativa é. Quando a resposta se perde, o app faz `GET /imports/{id}` e libera a edição se o lote
aparece aberto. Os testes mostram dois defeitos:

1. **Leitura intermediária.** Com a confirmação gravada e ainda sem `COMMIT`, o `GET` devolve exatamente o lote de
   antes, tanto se a tentativa vai dar certo quanto se vai falhar. "Aberto" não é um resultado. Se a pessoa refaz a
   lista, 4 entregas viram 8 na mesma rota, ou 4 em cada uma de duas rotas.
2. **Versão trocada.** Uma confirmação enviada depois da edição de outro aparelho aceita a versão nova. Foram revisadas
   2 paradas e entraram 3. O banco não guarda a versão revisada nem a tentativa.

O que já protege e deve continuar: o mesmo lote nunca entra em duas rotas, a edição do mesmo lote na janela é recusada,
`@Version` recusa a confirmação que já leu V quando outra gravação efetiva V+1, e o rollback desfaz a marca do lote.

## Decisão proposta

**1. Confirmação identificada.** O pedido passa a levar `version` (a revisada) e o cabeçalho `Idempotency-Key`
(identificador da tentativa, como na criação de rota). A intenção é: usuário (do token), lote, rota, versão, política e
tentativa. Na mesma transação de hoje, o servidor:
- recusa com `VERSION_CONFLICT` se a versão atual não é a revisada;
- grava no lote a tentativa, a versão revisada e a política, junto com `committedRouteId`.

**2. Recuperação que decide.** Uma operação nova, `POST /imports/{id}/commit-recovery`, com `version` e a tentativa. Ela
trava a linha do lote (`SELECT … FOR UPDATE`, com espera limitada) e responde uma destas:

| Estado sob a trava | Efeito | Resposta | App |
|---|---|---|---|
| lote já usado | nenhum | `COMMITTED`, rota, e se foi esta tentativa ou outra | mostra a rota |
| aberto, na versão enviada | versão avança para V+1 | `NOT_APPLIED` e o lote atual | libera a edição |
| aberto, versão já maior | nenhum | `NOT_APPLIED` e o lote atual | libera a edição |
| trava não obtida no limite | nenhum | `IN_PROGRESS` | **continua bloqueado** |

O limite de espera só decide quando responder. Ele nunca vale como prova de que a tentativa falhou. O `GET` continua sem
alterar nada e deixa de liberar a edição.

**Por que a tentativa antiga não grava depois de `NOT_APPLIED`:** se já leu V, o `@Version` a recusa; se ainda não
chegou, a comparação de versão a recusa; se já gravou, a trava espera o fim dela e a resposta é `COMMITTED`. A versão só
cresce, então V nunca volta a valer. **As duas partes são necessárias:** o teste mostra que avançar a versão sem o
pedido informar a revisada ainda deixa a tentativa atrasada entrar.

## Alternativas consideradas

| Critério | **A. Invalidar a versão no lote (recomendada)** | B. Registro durável de tentativa |
|---|---|---|
| Como encerra a tentativa | avança a versão sob trava | grava `CANCELLED` para o identificador, mesmo que o pedido não tenha chegado |
| Alcance | encerra **todas** as tentativas da versão V | encerra só aquele identificador; outra tentativa em V continua válida |
| Banco | 3 colunas anuláveis em `import_batch` | tabela, chave única por usuário e tentativa, retenção e exclusão com a conta |
| Reenvio | informa a rota; as contagens da resposta original não são guardadas | pode devolver a resposta original |
| Versão revisada | faz parte da solução | precisa ser acrescentada do mesmo jeito |
| Custo | menor; usa `@Version` e `requireVersion`, já existentes | maior; mais estados e uma segunda trava |

B só compensa se for preciso histórico de tentativas ou repetir a resposta original. Um lote tem no máximo uma
confirmação efetivada, então o registro no próprio lote basta.

Rejeitadas: **só a chave de idempotência** (não impede outro lote nem a troca de versão); **esperar alguns segundos e
consultar de novo** (não prova nada); **`GET` com trava ou que altera o lote** (leitura não pode ter efeito).

## Situações avaliadas

| Situação | A | B |
|---|---|---|
| Pedido ainda não chegou | recusado por versão depois da recuperação | recusado pela marca `CANCELLED` |
| Em curso | recuperação espera ou responde `IN_PROGRESS` | igual, pela chave única da tentativa |
| Concluída | `COMMITTED` com a rota | igual, com a resposta original |
| Mesmo identificador com conteúdo diferente | `IDEMPOTENCY_KEY_REUSED` se o lote já foi usado por ele; com o lote aberto, não há registro e valem versão e estado | sempre `IDEMPOTENCY_KEY_REUSED` |
| Queda do processo antes do `COMMIT` | o banco desfaz ao encerrar a conexão; até lá, `IN_PROGRESS` | igual, se o registro estiver na mesma transação; em transação separada, fica pendente e exige limpeza |
| Queda depois do `COMMIT` | `COMMITTED` | `COMMITTED` |
| Rollback por regra (duplicada, limite do plano) | lote aberto em V; a recuperação encerra | igual |
| Resposta da recuperação perdida | repetir é seguro: devolve o estado atual | igual |
| Troca de conta | lote e tentativa são do usuário do token; outra conta recebe 404 | igual |
| Cliente antigo, sem versão | ver "Compatibilidade" | igual |

## Garantias e limites

**Garantido depois de `NOT_APPLIED`:** nenhuma confirmação que informou a versão antiga será efetivada.
**Garantido sempre:** só entra na rota a versão que a pessoa informou ter revisado.

**Continua possível:**
- Dois lotes independentes com as mesmas entregas, por exemplo em dois aparelhos ou refazendo a lista por vontade
  própria. O código da encomenda barra só dentro da mesma rota. Avisar sobre lista parecida é outra decisão de produto.
- Se o sistema encerrar o app durante a dúvida, a tentativa se perde, porque o rascunho vive em memória. Guardar só
  identificadores (conta, lote, versão, tentativa e rota), sem endereços, resolveria; precisa de decisão própria.
- O geocodificador grava pontos sem avançar a versão. Isso não afeta um lote já pronto, em que nada está pendente, mas o
  app só pode confirmar a versão de uma leitura que já veio com `readyToCommit`.

## Compatibilidade

O app ainda não foi publicado. **Recomendo exigir versão e tentativa desde o início** (400 sem elas), com servidor e app
na mesma entrega. Aceitar pedidos sem versão durante uma transição mantém os dois defeitos abertos para esses clientes e
retira a garantia de `NOT_APPLIED`.

## Consequências

- Migração aditiva, contrato e cliente gerado mudam; o app troca o `GET` da dúvida pela recuperação e mantém o bloqueio
  em `IN_PROGRESS` ou sem rede.
- A recuperação ocupa uma conexão enquanto espera. O limite precisa ser curto e medido.
- Logs e erros levam só códigos e identificadores técnicos, sem endereço.
- **A comprovar na implementação:** os testes de viabilidade usam SQL direto. A trava e o avanço de versão pelo JPA, a
  exceção de espera esgotada (`55P03` chega hoje como erro SQL genérico) e a ordem das travas precisam de teste próprio.

## Decisões pendentes

- **CTO:** alternativa A ou B; nomes e códigos de resposta; limite de espera.
- **PO:** autorizar a mudança de contrato e a migração; exigir a versão sem período de transição.
