# HANDOFF — CHATGPT CTO · Investigação US-1218

_Sessão de 2026-12-24 · branch local `test/us-1218-confirmacao-tardia` · **sem push, PR nem merge**. Só testes e
documentação: produção, API, cliente gerado, segurança e banco não mudaram._

**Base:** `c811b04`, a `main` atual, confirmada pelo CTO. Inclui a 014-A-R1, aprovada tecnicamente (CI verde, 517
testes). O documento anexo cita `549933e`. Em `services/` não há diferença entre os dois commits.

## Resultado

As duas situações se reproduzem. Testes: `routes/api/LateCommitIT.java` (`27b31ba`), 13 casos. Usam os endpoints reais, em
threads e conexões diferentes. Portões param a requisição depois de ler o lote ou depois de gravar e antes do `COMMIT`;
não há `sleep`.

**1. Leitura intermediária**

| Passo | Observado |
|---|---|
| A grava e para antes do `COMMIT` | linha do lote travada (`55P03`), rota com 0 encomendas |
| B faz `GET` do lote | resposta idêntica à de antes da tentativa |
| A termina com sucesso | lote com `committedRouteId`, 2 paradas e 4 encomendas |
| A falha no `COMMIT` | lote aberto na mesma versão, rota vazia |

O `GET` de B é igual nos dois desfechos, então não serve como decisão final. Uma segunda importação da mesma lista, com
outro ID, depois dessa leitura:
- na mesma rota: 4 entregas viram **8**, nas mesmas 2 paradas;
- em outra rota: 4 em cada uma, e a segunda é efetivada antes da primeira;
- o mesmo ocorre se a tentativa antiga ainda nem chegou ao servidor. Nesse caso não há trava que a revele.

**2. Versão revisada.** A pessoa revisa V com 2 paradas. Outro aparelho separa uma encomenda e o lote segue pronto em
V+1. A confirmação antiga é aceita e entram **3 paradas**. O banco não guarda a versão revisada nem a tentativa.

**3. Controles, todos preservados**
- Mesmo lote em duas rotas: uma vale, a outra recebe `VERSION_CONFLICT` e fica vazia.
- Edição que efetiva V+1 depois de a confirmação ler V: confirmação recusada, rota vazia.
- Editar o mesmo lote na janela: edição recusada (409).
- Código de encomenda repetido: recusado na mesma rota, com rollback da marca do lote. Em outra rota é aceito.
- Outra conta recebe 404 durante a janela.

## Proposta: ADR-0011

Recomendo a recuperação transacional, sem tabela de tentativas:
1. a confirmação informa a versão revisada e o identificador da tentativa;
2. uma operação de recuperação trava o lote e responde `COMMITTED`, `NOT_APPLIED` (avançando a versão) ou `IN_PROGRESS`;
3. o app só libera a edição com `NOT_APPLIED`.

Ensaio com SQL de teste: a trava espera a tentativa e devolve a rota dela; avançar a versão derruba a tentativa que já
leu o lote. **Avançar a versão sozinho não basta:** hoje a tentativa atrasada ainda entra, porque não informa a versão.
A comparação com o registro durável e as situações pedidas estão na ADR.

## O que muda nos testes com a correção

- `staleConfirmationCommitsAVersionTheDriverDidNotReview`: de 200 para `VERSION_CONFLICT`.
- `advancingTheVersionDoesNotStopARequestWithoutTheReviewedVersion`: idem, com a versão informada.
- Os testes "SEGUE POSSÍVEL" não mudam no servidor: são lotes independentes. A correção é o app não chegar lá.
- Se a versão for obrigatória, todos os pedidos de confirmação dos testes passam a enviá-la.

## Validação

| Verificação | Resultado |
|---|---|
| `LateCommitIT` | 13 aprovados; duas execuções isoladas e uma na suíte completa |
| `./mvnw verify` | 287 unitários e 208 de integração aprovados (eram 195); 4 pulados (exigem OSRM) |
| App | não executado: nada mudou nele |

## Limites

- A falha no `COMMIT` foi simulada por exceção no teste; não houve queda real de processo nem de banco.
- O comportamento do app foi lido no código, sem teste ponta a ponta com o servidor.
- A trava pelo JPA e o tempo de espera ainda precisam de teste na implementação.
- Lotes independentes com a mesma lista continuam podendo duplicar entregas depois da correção.

## Decisões necessárias

- **CTO:** aprovar a alternativa A ou pedir a B; definir limite de espera e códigos de resposta.
- **PO, depois do CTO:** autorizar a mudança de contrato e a migração; exigir a versão desde o início (recomendado, o app
  não foi publicado); push e merge desta branch.

## Próxima ação

Avaliação do CTO. A implementação, a 014-B e a 3.3 não foram iniciadas.
