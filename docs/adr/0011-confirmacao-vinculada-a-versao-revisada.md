# ADR-0011 — Confirmação do lote vinculada à versão revisada, com recuperação que encerra a tentativa

- **Status:** **Aceita** — alternativa A aprovada tecnicamente pelo CTO (CTO REVIEW US-1218-R1) e autorizada pelo PO em
  2026-12-24 (contrato, migração aditiva, versão e chave obrigatórias desde a primeira entrega). **Na `main`
  (`e39b280`); a persistência da tentativa (US-1220) e as correções da revisão do CTO também
  (`62f8665`, `f0c7bb8`), aprovadas para o alpha interno em 2026-12-26.**
- **Data:** 2026-12-24
- **Origem:** US-1218 (CTO REVIEW 014-A, investigação US-1218 e CTO REVIEW US-1218-R1)
- **Evidência:** `LateCommitIT` e `CommitRecoveryIT` (`services/backend/src/test/java/br/dev/deliveryintelligence/routes/api/`);
  no app, `confirmation_regression_test.dart` (grupos 6 e 7) e `backend_contract_test.dart`

## Contexto

_Descreve o comportamento anterior à implementação._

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

## Decisão técnica (alternativa A, CTO REVIEW US-1218-R1)

O próprio lote é o registro da confirmação vencedora (`commit_key`, `commit_version` e `commit_policy`, migração V19).

**1. Confirmação identificada.** `POST /api/v1/routes/{id}/imports/{batchId}/commit` continua no mesmo endereço e passa a
exigir `version` (a revisada) e `Idempotency-Key` (a tentativa). A intenção é: conta do token, lote, rota, versão,
política efetiva e chave. Chave, versão e política são gravadas com o destino, na mesma transação das entregas.

**2. Recuperação que decide.** `POST /api/v1/imports/{id}/commit-recovery`, com `version`, `Idempotency-Key`, rota
esperada e política efetiva. Localiza o lote pela conta e pelo ID **sob trava**, na mesma transação. O `GET` continua
sem efeito e deixa de liberar a edição.

| Situação | HTTP e código | Conduta |
|---|---|---|
| Confirmação válida | 200 | uma gravação atômica |
| Confirmação de lote já usado | 409 `IMPORT_ALREADY_COMMITTED`, mesmo no reenvio da vencedora | recuperar o destino |
| Mesma chave gravada, intenção diferente | 409 `IDEMPOTENCY_KEY_REUSED` (tem precedência) | corrigir o pedido |
| Recuperação de lote confirmado | 200 `COMMITTED` | rota realmente gravada e atribuição: própria, outra ou desconhecida |
| Recuperação, aberto, versão atual igual a V | 200 `NOT_APPLIED` | avança V de forma atômica; só responde depois do `COMMIT`; exige nova revisão |
| Recuperação, aberto, versão atual maior que V | 200 `NOT_APPLIED` | devolve o estado atual, sem avançar de novo |
| Versão futura na recuperação, ou divergente ao confirmar | 409 `VERSION_CONFLICT` | reconciliar; nunca trocar a versão e reenviar |
| Espera esgotada na recuperação | 503 `COMMIT_STATUS_UNKNOWN`, `Retry-After: 2` | manter o bloqueio; repetir só a recuperação, com os mesmos dados |
| Campo ausente ou inválido | 400 `VALIDATION_FAILED` | corrigir; não presumir o desfecho da tentativa |
| Lote inexistente ou de outra conta | 404 | não inferir que a confirmação falhou |

**Escopo por versão.** `NOT_APPLIED` encerra **todas** as tentativas de V, inclusive a de outro aparelho, que terá de
revisar V+1. É o custo aceito da alternativa A.

**Limites da chave.** Ela identifica a tentativa no lote. Com o lote aberto não há histórico: a proteção é a versão. O
contrato não promete detectar toda reutilização de chave descartada nem repetir as contagens da resposta original.

**Prazo.** 1.000 ms por aquisição de trava, configurável e local à transação da recuperação. Não limita a duração total
do endpoint. O `55P03` desta aquisição é tratado depois do rollback, sem mudar o tratamento global de 503. Pode haver
outro escritor, por isso o código diz "resultado desconhecido", e não "em andamento". O prazo nunca prova uma falha.
Medir latência e ocupação do pool antes do piloto.

**Registros antigos.** Migração aditiva, com campos opcionais. Lote confirmado antes dela devolve `COMMITTED` com
atribuição desconhecida.

**Regra do app.** Captura V na revisão pronta, mantém a chave durante a dúvida e nunca troca V pela versão mais recente.
Só `NOT_APPLIED` da conta, do lote e da tentativa ainda ativa libera a edição; resposta de tentativa anterior é ignorada.
`GET` aberto, rede, sessão perdida, 404, 409 e 503 não bastam. Com `COMMITTED`, mostra o destino efetivo. Nunca repete a
confirmação sozinho.

**Regra do transporte (2026-12-26).** A confirmação leva chave, mas é de envio único (`ReplayPolicy`): não é repetida por
falha de rede, 503 ou renovação da sessão. Um 401 prova que nada foi gravado; a sessão é renovada e a pessoa toca de novo.
A recuperação pode ser repetida pelo transporte até 2 vezes, com os mesmos dados. As demais operações com chave não mudam.

**Por que a tentativa antiga não grava depois de `NOT_APPLIED`:** se já leu V, o `@Version` a recusa; se ainda não
chegou, a comparação de versão a recusa; se já gravou, a trava espera o fim dela e a resposta é `COMMITTED`. A versão só
cresce, então V nunca volta a valer. Avançar a versão sem o pedido informar a revisada não basta.

## O que está provado e o que falta

| Afirmação | Situação |
|---|---|
| V antiga é recusada, antes ou depois da recuperação, inclusive chegando tarde; outro aparelho precisa revisar V+1 | provado pelos endpoints |
| A recuperação espera a tentativa em curso e devolve a rota dela, ou encerra V se ela falhou | provado, com o bloqueio visto no PostgreSQL |
| Duas recuperações simultâneas avançam a versão uma vez; repetir V preserva V+1 | provado, idem |
| `NOT_APPLIED` só sai depois do `COMMIT`: se ele falha, a resposta é erro e V continua valendo | provado com falha simulada antes do `COMMIT` |
| Reenvio, conflito de intenção, registro antigo, rota arquivada, outra conta, 400 sem versão ou chave | provado pelos endpoints |
| Trava ocupada além de 1 s: 503 próprio, `Retry-After: 2`, lote igual, limite não fica na conexão do pool | provado com a configuração padrão |
| Localização obrigatória: o ponto que chega depois não muda a versão nem traz V de volta | provado com o worker real |
| App: resposta perdida, pedido atrasado, recuperação inconclusiva, troca de conta, respostas atrasadas | provado com servidor falso; os dois primeiros também contra o servidor real |
| Envio único atravessando os interceptores do app, com a chamada real do repositório | provado com respostas simuladas e contra o servidor real |
| Queda real do processo ou do banco no meio da gravação | **não testado** |
| Latência da recuperação e ocupação do pool sob carga | **não medido**; fazer antes do piloto |

## Alternativas consideradas

| Critério | **A. Invalidar a versão no lote (escolhida)** | B. Registro durável de tentativa |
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
| Em curso | recuperação espera ou responde `COMMIT_STATUS_UNKNOWN` | igual, pela chave única da tentativa |
| Concluída | `COMMITTED` com a rota | igual, com a resposta original |
| Mesmo identificador com conteúdo diferente | `IDEMPOTENCY_KEY_REUSED` se o lote já foi usado por ele; com o lote aberto, não há registro e valem versão e estado | sempre `IDEMPOTENCY_KEY_REUSED` |
| Queda do processo antes do `COMMIT` | o banco desfaz ao encerrar a conexão; até lá, `COMMIT_STATUS_UNKNOWN` | igual, se o registro estiver na mesma transação; em transação separada, fica pendente e exige limpeza |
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
- Se o app for desinstalado, ou os dados dele apagados, durante a dúvida, a tentativa se perde.
- O geocodificador grava pontos sem avançar a versão. Isso não afeta um lote já pronto, em que nada está pendente, mas o
  app só pode confirmar a versão de uma leitura que já veio com `readyToCommit`.

## Compatibilidade

O app ainda não foi publicado. Versão e chave são exigidas desde o início (400 sem elas), com servidor e app na mesma
entrega. Aceitar pedidos sem versão durante uma transição mantém os dois defeitos abertos para esses clientes e
retira a garantia de `NOT_APPLIED`.

## Consequências

- Migração aditiva; contrato e cliente gerado mudam; app e servidor saem na mesma entrega.
- A recuperação ocupa uma conexão enquanto espera, até o prazo da trava.
- Logs e erros levam só códigos e identificadores técnicos, sem endereço.
- **Reabrir a alternativa B** se o produto exigir cancelar uma tentativa isolada, histórico completo ou a resposta
  original exata.
- Versão que não é número (`version=abc`) recebe 400 `INVALID_PARAMETER`, o código que a API já usa para parâmetro com
  tipo errado. Ausente ou negativa recebe `VALIDATION_FAILED`.
- Arquivar a rota não solta o lote: ele continua usado, e a recuperação informa a rota arquivada.

## Reinício do app durante a dúvida (US-1220)

O app grava a tentativa no armazenamento comum do aparelho **antes** de enviar a confirmação: chave, lote, rota, versão,
política e hora. Nenhum endereço, foto, texto da lista ou token. Um registro por conta, identificada pelo `sub` do access
token, lido sem rede.

| Situação | Regra |
|---|---|
| Não deu para gravar, ou para ler o que já existe | nada é enviado; o app avisa e a pessoa tenta de novo |
| App aberto de novo | a lista volta bloqueada, sem chamar o servidor; a pessoa confere (mesma recuperação) ou descarta |
| Registro corrompido ou de formato desconhecido | não prova nada e não é apagado: entrada bloqueada, com aviso, atalho para as rotas e descarte confirmado pela pessoa. O app não inventa uma chave para recuperar |
| Leitura falhou ao abrir e há registro | aparece ao confirmar, antes de qualquer envio. A lista nova é posta de lado e volta depois, exigindo conferência e destino |
| Resposta de recuperação incompleta ou contraditória | não prova nada: o registro fica (critérios abaixo) |
| `COMMITTED`, `NOT_APPLIED` ou recusa comprovada | o registro é apagado. Em `NOT_APPLIED`, o rascunho é refeito com as linhas do servidor |
| Falta de rede, 409 ambíguo ou 503 | o registro fica |
| Lote removido (404) | não prova nada: continua bloqueado, com a orientação de ver as rotas; só a pessoa descarta |
| Sair da conta ou sessão encerrada | o registro fica e só volta para a mesma conta |
| Outra conta no aparelho | não lê nem altera o registro, nem vencido nem ilegível |
| Conta excluída pelo app | o registro é apagado junto |
| Ninguém resolveu | vence em 30 dias (proposta) e é apagado quando a mesma conta abre o app |

**O que o app aceita como prova.** `NOT_APPLIED`: mesmo lote, sem rota no envelope nem no lote, sem autoria, versão maior
que a enviada e linhas presentes. `COMMITTED`: mesmo lote, a mesma rota no envelope e no lote, e autoria conhecida; `OWN`
só vale para a rota pedida. `OTHER` e `UNKNOWN` podem mostrar outra rota, sem dar sucesso a esta tentativa.

**Durabilidade.** O `shared_preferences` avisa que a conclusão da escrita não garante a gravação em disco. No emulador
Android, o registro sobreviveu a `kill -9` nos dois cenários, logo após o envio. Isso cobre a morte do processo, não falta
de energia, falha do sistema nem iOS. Alternativas, se o PO e o CTO quiserem garantia durável:

| Alternativa | Ganho | Custo |
|---|---|---|
| A. Manter como está | nenhum trabalho | resta a janela entre a escrita e o disco |
| B. Arquivo próprio com `flush` e troca atômica | usa só `dart:io`; reduz a janela | código e testes próprios; no iOS, `fsync` não garante tudo |
| C. SQLite transacional | serve também ao offline da 3.4 | dependência nova; migração do registro |
| D. O servidor informa lotes gravados há pouco ao abrir o app | funciona mesmo sem registro, após reinstalar e em outro aparelho | muda o contrato; exige decidir o que mostrar |

Recomendação: A no teste interno; D avaliada antes do piloto, por ser a única que cobre a perda do registro; C junto da 3.4.

Se apagar o registro falhar, o pior caso é uma conferência a mais. Desinstalar o app ou limpar os dados dele apaga o
registro, e outro aparelho não o conhece.

## Decisões pendentes do PO

- Prazo do registro, junto com a retenção do servidor. Vencer não prova que o envio falhou. O CTO recomenda manter o
  registro ao sair da conta, restrito ao mesmo titular.
- Tecnologia de armazenamento ou reconciliação no servidor (tabela de durabilidade acima).
