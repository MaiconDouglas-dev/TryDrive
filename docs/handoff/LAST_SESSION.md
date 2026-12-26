# HANDOFF — CHATGPT CTO · Revisão da US-1218 e da US-1220

_Sessão de 2026-12-26 · branch local `fix/us-1220-r1-recuperacao`, sobre a `main` em `62f8665` · **sem push, PR nem merge**.
Só o app mudou: servidor, contrato e banco são os mesmos, sem dependência nova._

## 1. Patch do CTO, antes e depois

`git apply --check` limpo. Na base, **os 7 casos falharam**; os controles passaram. Agora os 7 passam.

| Caso | Antes | Agora |
|---|---|---|
| Registro ilegível após resposta perdida | novo `POST` de confirmação enviado | nenhum envio; entrada bloqueada |
| Abrir B com registro desconhecido de A | registro de A apagado | intacto; A continua bloqueada |
| `NOT_APPLIED` sem versão nem linhas | lista liberada | dúvida mantida |
| `NOT_APPLIED` com a versão original | lista liberada | dúvida mantida |
| `NOT_APPLIED` sem linhas | lista liberada | dúvida mantida |
| `NOT_APPLIED` com rota no envelope | lista liberada | dúvida mantida |
| `OWN` em rota diferente da pedida | sucesso falso | dúvida mantida |

## 2. Correções

- **Prova antes de esquecer:** `provesNotApplied` e `provesCommitted` (`commit_attempt.dart`) validam lote, versão, linhas,
  rota e autoria. Sem prova, a tentativa e "Conferir de novo" continuam, sem repetir a confirmação.
- **Leitura por conta:** `StoredAttempt` separa ausente, pendente e ilegível; erro do aparelho lança. Só o registro vencido
  da própria conta é apagado.
- **Registro ilegível:** aviso, "Ver minhas rotas" e descarte com aviso de duplicação. Só libera depois de apagar de fato.
- **Leitura que falhou ao abrir:** o rascunho novo não se perde. Volta depois da dúvida, sem destino e pedindo conferência,
  porque pode ser a mesma lista.
- **Exclusão de conta:** a conta é identificada antes do pedido; antes, o registro podia ficar sem dono se a sessão caísse.
- **Troca de sessão:** a resposta tardia da recuperação não apaga o registro da conta anterior (teste novo).

## 3. Encerramento real (emulador Android, armazenamento nativo)

App de depuração, servidor local e um proxy que descarta a resposta. Dados sintéticos. Processo morto com `kill -9` assim
que o proxy viu a confirmação. Evidência em `evidence/us-1220-r1/`.

| Cenário | Confirmações | Recuperações | Rota no servidor |
|---|---|---|---|
| 1. Servidor gravou, resposta perdida | 1 | 1 | 2 encomendas, 2 paradas |
| 2. Pedido não chegou | 1 barrada + 1 após conferência | 1 | de 2 para 4 encomendas (a segunda lista entrou uma vez) |

No cenário 2, o registro foi alterado para um formato desconhecido: o app bloqueou e preservou; restaurado, recuperou. Nos
dois casos, reabrir o app não enviou nada sozinho. Executado uma vez por cenário.

## Validação

| Verificação | Resultado |
|---|---|
| `flutter analyze` | sem avisos |
| App | 570 testes (eram 557) e 6 goldens, sem atualizar imagens |
| Contrato com servidor real | 12 aprovados |
| Build Android de depuração | aprovado |
| Log do servidor | sem endereço nem chave |
| `./mvnw verify` | não executado: o servidor não mudou |

## Não verificado e limites

- Aparelho físico, iOS, falta de energia e falha do sistema. O `kill -9` não prova gravação em disco.
- Registro vencido de uma conta que não volta a abrir o app fica no aparelho (só identificadores).
- Se, depois de uma leitura que falhou ao abrir, a pessoa sair da tela de sucesso pelo "Voltar" e já colar outra lista, a
  lista posta de lado é substituída.
- Dois lotes independentes ainda podem repetir entregas. **O piloto continua não liberado.**

## Decisões pendentes

1. PO: prazo do registro, junto com a retenção do servidor. Nada mudou no prazo nem no logout.
2. PO e CTO: durabilidade (ADR-0011). Recomendo manter no teste interno e avaliar a reconciliação no servidor antes do piloto.
3. CTO: aceite integrado do app. 014-B e 3.3 não foram iniciadas.
