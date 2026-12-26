# HANDOFF — CHATGPT CTO · US-1218, confirmação segura para o alpha

_Sessão de 2026-12-26 · branch local `fix/us-1218-confirmacao-segura`, sobre `bf6ee28` · **sem push, PR nem merge**. Contém a
implementação da ADR-0011 de 24/12 (`SESSION_2026-12-24_US_1218_ADR_0011.md`), feita antes deste roteiro e aproveitada, mais
a correção do reenvio automático. O servidor não mudou nesta sessão._

## 1. Reenvio automático: o achado procede

A chave que a ADR-0011 pôs na confirmação ativou o reenvio do transporte. O handoff de 24/12 dizia que a confirmação nunca
era reenviada; estava errado. Os testes de tela não passam pelos interceptores e não mostravam isso.

| `import_commit_replay_test.dart` (CTO) | Envios antes | Envios agora |
|---|---|---|
| Timeout de leitura | 2 | 1 |
| 503 com `Retry-After: 2` | 2 | 1 |
| 401 e sessão renovada | 2 | 1 |
| Controle: criação de rota com timeout | 2 | 2 |
| Controle: GET depois de renovar a sessão | 2 | 2 |

- **Regra:** `ReplayPolicy` marca a confirmação como envio único, pelo método e endereço do pedido real. Vale nos dois
  interceptores. Nenhum marcador existe só no teste.
- **401:** a sessão é renovada para a próxima ação e o app avisa "A lista ainda não entrou na rota. Toque em adicionar de
  novo." Se a renovação falha por rede, vale o 401, que prova que nada foi gravado.
- **Recuperação:** o transporte a repete no máximo 2 vezes, em sequência, com os mesmos dados. O controlador a chama uma vez.
- `commit_single_send_test.dart` faz a chamada por `RoutesRepository` e cliente gerado, inclusive pela cadeia do app.

## 2. Vínculo sem confirmação local

Já estava separado: `IMPORT_ALREADY_COMMITTED` ao corrigir, localizar ou revisar, sem tentativa própria, só consulta o lote
por `GET`. Não cria chave nem encerra a versão. A mesma rota não prova autoria: só `OWN` conclui.

## 3. Matriz de aceite

| Cenário | Resultado | Onde |
|---|---|---|
| 4 encomendas em 2 paradas, resposta perdida após gravar | 1 `POST` de confirmação, 1 recuperação; rota com 4 e 2, conferida também no banco | contrato, servidor real |
| Recuperação antes de o pedido chegar | 409 `VERSION_CONFLICT`; rota vazia | contrato e `LateCommitIT` |
| Segundo aparelho separa encomenda | 409; nada gravado; app pede nova conferência | `LateCommitIT`, `confirmation_regression_test` |
| Recuperação de V repetida ou simultânea | V+1 preservada; uma só invalidação | `LateCommitIT` |
| Outra tentativa na mesma rota; registro antigo | `OTHER`; `UNKNOWN` | `CommitRecoveryIT` |
| Trava, rede instável, resposta fora de ordem | sem reenvio nem lista nova | testes de transporte e do app |
| Chave ou versão ausente; outra conta; chave divergente | 400; 404; 409 | `CommitRecoveryIT`, `ApiSecuritySweepIT` |
| Localização obrigatória | corrigir a linha muda a versão; o worker só completa linha pendente, e lote pendente não confirma | `ImportGeocodingIT` |

## Validação (execução local)

| Verificação | Resultado |
|---|---|
| `./mvnw verify` | 287 unitários e 225 de integração aprovados; 4 pulados (`OsrmContractIT`) |
| App | `flutter analyze` sem avisos; 541 testes (eram 528) e 6 goldens |
| Contrato contra o servidor local | 12 aprovados; a resposta se perde num adaptador que só existe no teste |
| Builds de depuração | Android e simulador iOS |
| Logs do servidor no contrato | sem endereço nem chave |

## Limites

- **Fechar o app ou perder a sessão durante a dúvida apaga a tentativa e o bloqueio (US-1220). O piloto não está liberado.**
- Dois lotes independentes ainda podem conter as mesmas entregas.
- Com `di.imports.location.required=false` (não é o padrão), o worker pode mudar um lote já pronto sem mudar a versão. Não
  usar essa opção no alpha.
- `version=abc` recebe 400 `INVALID_PARAMETER`, código que a API já usava para tipo errado.
- Não testados: queda real do processo ou do banco, latência e pool sob carga, aparelho físico. O CI não rodou nesta branch.
- Servidor e app precisam sair juntos.

## Decisões necessárias

- **CTO:** revisar a implementação e o `INVALID_PARAMETER`.
- **PO:** push, PR e merge; autorizar a US-1220.

## Próxima ação

Revisão do CTO. A 014-B e a 3.3 não foram iniciadas.
