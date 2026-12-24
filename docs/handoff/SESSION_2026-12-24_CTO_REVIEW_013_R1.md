# HANDOFF — CHATGPT CTO · CTO REVIEW 013-R1

_Sessão de 2026-12-24 · branch local `fix/confirmacao-e-paradas`, a partir da `main` em `9ef0e88` · **sem push nem
merge**. A ENV-001 e a 013 já estão na `main`; a evidência delas está em `SESSION_2026-12-23_CTO_REVIEW_013.md`, sem
alteração. Backend, contrato, planos e dependências não mudaram. O 3.2.4 **não** foi iniciado._

## Resultado

**1. Lote possivelmente já usado (`d33f1e5`).** A hipótese se confirmou, com 409 e também com resposta perdida.
- `commitLocked` protege lote, linhas e destino no controlador (texto, linhas, colagem, leitura, destino, envio,
  confirmação, correção e nova localização) e nas telas. Colar, digitar e ler mostram um aviso que leva à conferência.
- "Conferir de novo" consulta o mesmo lote, uma vez por toque, sem repetir o `POST`. Falha na consulta não libera nada.
- `committedRouteId` igual ao destino pedido: conclui uma vez e encerra o rascunho. Outra rota: mostra a rota real, sem
  sucesso e sem devolver as linhas. Lote aberto: volta a editar e confirmar, no mesmo lote.
- Vale também para lote confirmado em outro aparelho, percebido ao corrigir, localizar ou consultar.
- Só uma recusa clara do servidor (400, 401, 403, 404, 409 de outro tipo, 422, 429) conta como "não gravou". Antes, 503
  e resposta inesperada também contavam.
- Descartar com dúvida avisa que as entregas podem ficar duplicadas.
- **Achado extra, corrigido:** a tela de colar, aberta enquanto a confirmação terminava, mantinha as linhas já usadas, e
  um toque no campo as devolvia ao rascunho.

**2. Limite de paradas (`b018897`).**
- `stopRange` estima mínimo e máximo. Só o mínimo, feito de lugares certamente diferentes, bloqueia. Se só o máximo passa
  do limite, o app avisa que a contagem é aproximada e deixa incluir.
- "R." e "Rua", "Dr." e "Doutor" ou uma palavra a menos não provam lugar diferente. Número, CEP, UF, cidade (nos
  endereços rotulados) e via numerada diferentes provam.
- O aviso de repetição usa a mesma comparação. O texto agora diz "parece já estar na lista".
- Não replica o agrupamento do servidor: sem tabela de tipos de via e sem localização.

Arquivos: `address_entry_controller.dart`, `correction_match.dart`, `scan_session.dart`, telas de conferência, colagem,
formulário, leitura e início, `pending_review_notice.dart` (novo) e textos.

## Testes

| Verificação | Antes (`9ef0e88`) | Depois |
|---|---|---|
| Confirmação em dúvida (12 testes, servidor simulado) | 12 falham | 12 passam |
| Contagem e repetição (17 testes) | 9 falham | 17 passam |
| Tela, limite de uma parada (1 teste) | falha | passa |

| Validação final | Resultado |
|---|---|
| Suíte equivalente ao CI (simulação) | **461 aprovados** (eram 431) |
| Imagens de referência | 6 aprovadas |
| Formatação, `flutter analyze` | sem problemas |
| Contrato contra o backend local | 10 aprovados; incluem o 409 e `committedRouteId` reais |
| Build debug Android e iOS (simulador) | ✓ / ✓ |
| Nativos, OCR e câmera | não repetidos: nenhum código nativo mudou |
| Aparelho físico | não executado (US-1211) |

A perda de resposta foi simulada no app; não foi provocada contra o backend local.

## Pendências e limites

- **Gravação tardia:** se o `GET` disser "aberto" e o `POST` anterior ainda estiver em andamento no servidor, a pessoa
  pode editar e criar outro lote antes de a gravação valer. Fechar essa janela exige mudança no backend.
- **Memória:** se o sistema encerrar o app durante a dúvida, o bloqueio some junto com o rascunho.
- **Estimativa:** o app não conta as paradas que a rota já tem. O servidor decide na confirmação.
- **US-1212:** nome na mesma linha de um bairro rotulado ainda entra como bairro. Registrado, sem heurística.
- **US-1211** segue aberta.

## Decisões necessárias

- **CTO:** revisar a 013-R1; dizer se a gravação tardia merece item de backend (confirmação idempotente).
- **PO:** push e merge; aparelho e etiquetas; aceite da ADR-0010.

## Próxima ação

Revisão do CTO. Commits: `d33f1e5` item 1 · `b018897` item 2 · documentação em seguida.
