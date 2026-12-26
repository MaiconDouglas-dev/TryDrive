# HANDOFF — CHATGPT CTO · US-1220, confirmação que sobrevive ao fechamento do app

_Sessão de 2026-12-26 · branch local `feat/us-1220-tentativa-persistida`, sobre `e39b280` · **sem push, PR nem merge**. Só o
app mudou; servidor, contrato e banco são os mesmos._

## 1. Defeito reproduzido antes da correção

O servidor grava a lista, a resposta se perde e o app é fechado. Ao abrir, a pessoa manda a mesma lista de novo:
a rota ficava com **4 encomendas em vez de 2**. Agora fica com 2, e o rascunho novo é bloqueado.

## 2. O que foi feito

- `CommitAttemptStore`: um registro por conta, com chave, lote, rota, versão, política e hora. Sem endereço, foto ou token.
- É gravado **antes** do `POST`. Se gravar ou ler falhar, nada é enviado e o app avisa.
- Ao abrir, a dúvida volta bloqueada e sem chamar o servidor. "Conferir de novo" usa a recuperação da ADR-0011 com os
  mesmos dados. `NOT_APPLIED` refaz o rascunho com as linhas do servidor.
- A conta vem do `sub` do access token, lido sem rede. Só separa dados locais; não autoriza nada.
- Textos novos na Home, na conferência e em Privacidade.

As regras de limpeza, prazo, troca de conta e lote removido estão na ADR-0011, "Reinício do app durante a dúvida".

## 3. Cenários (`restart_regression_test.dart`)

| Cenário | Resultado |
|---|---|
| Gravou e fechou | abre bloqueado; uma recuperação; sucesso na rota certa; nenhum reenvio |
| Não chegou e fechou | rascunho refeito; nova confirmação grava uma vez |
| Aparelho não grava, ou não lê ao abrir | nenhum envio |
| Outra conta; sair e voltar | não vê; reaparece para a dona |
| Lote removido (404); sem rede | continua bloqueado; só a pessoa descarta |
| Registro vencido ou ilegível | apagado ao abrir |
| Tela de 320 pt com texto 2.0x | sem corte |

Controle negativo: sem a restauração ao abrir, 6 desses testes falham. O primeiro cenário ainda passa, porque a
confirmação lê o registro de novo antes de enviar.

## Validação (execução local)

| Verificação | Resultado |
|---|---|
| App | `flutter analyze` sem avisos; 557 testes (eram 541) e 6 goldens |
| Contrato contra o servidor local | 12 aprovados, agora com gravação, resposta perdida, app recriado e recuperação |
| Builds de depuração | Android e simulador iOS |
| Logs do servidor no contrato | sem endereço nem chave |
| `./mvnw verify` | não executado: o servidor não mudou |

## Limites

- O fechamento foi simulado recriando o app nos testes. **Não foi feito em aparelho nem no simulador**, e o plugin de
  preferências foi trocado por um equivalente em memória.
- Fechar o app entre criar a rota nova e confirmar deixa uma rota vazia, sem encomenda duplicada.
- Desinstalar o app durante a dúvida apaga o registro. Dois lotes independentes ainda podem repetir entregas.

## Decisões pendentes

1. PO: prazo de 30 dias para um registro que ninguém resolveu.
2. PO: manter o registro ao sair da conta (apagar reabriria o defeito).
3. CTO: revisão da US-1218 e da US-1220. O piloto continua não liberado; 014-B e 3.3 não foram iniciadas.
