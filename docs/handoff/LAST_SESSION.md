# HANDOFF — CHATGPT CTO · CTO REVIEW 014-A

_Sessão de 2026-12-24 · ciclo 3.2.4, primeira parte da US-1206 · branch local `feat/conferencia-de-paradas`, a partir da
`main` em `90cf672` · **sem push nem merge**. A 013-R1 já está na `main`. Backend, contrato, clientes gerados e
dependências não mudaram. A 014-B e a 3.3 **não** foram iniciadas._

## Resultado (`25bc50b`)

- **Conferência:** o resumo separa encomendas ativas, paradas previstas (`stats.stops`) e pendências. Cada linha mostra
  endereço, complemento e motivo em português. Linha retirada vai para "Retiradas da lista"; linha ativa sem grupo aparece.
- **Busca:** lupa no cabeçalho, por rua ou número, sem diferenciar acento ou caixa. Não muda lote, totais, ordem nem
  grupos. Ao fechar, a lista volta à mesma posição.
- **Texto e local separados:** "Aceitar como está" só quando todas as ocorrências permitem. Nos candidatos nada vem
  marcado; aparecem precisão, origem e divergências. Sugestão da memória privada é explicada. Opções iguais ou sem dados
  não podem ser escolhidas: resta corrigir ou retirar.
- **Escolha do local:** `PUT …/location` com o `candidateRank` recebido (inclusive zero), versão atual e
  `remember=false`, seguido de `GET` do mesmo lote. `SNAP_FLAG` vira aviso. 422 e 503 explicam que nada foi salvo.
- **Grupo:** o painel mostra todas as encomendas afetadas, mesmo com filtro. Confirmar grava um membro por vez, com a
  versão nova a cada resposta, e para se algo mudar. Quem já estava confirmado não é regravado. Os campos `FIXED` vão
  junto e a linha `PENDING` continua `PENDING`: nenhum problema de texto é aceito de carona.
- **Falhas:** resposta perdida, conflito de versão ou resposta parcial leva a **uma** consulta ao mesmo lote. A prova é o
  local, o grupo ou a separação que o servidor devolve, não `lineChanged`. Nunca há reenvio automático. Lote com
  `committedRouteId` segue a reconciliação da 013-R1.
- **Correção junto:** linha corrigida e depois aceita voltava ao rascunho com o texto original; agora mantém a correção.

Arquivos: `stop_review.dart` e `line_review_sheet.dart` (novos), `address_entry_controller.dart`,
`imports_repository.dart`, `correction_match.dart`, `review_screen.dart`, `entry_messages.dart`, `grouped_list.dart`,
`overlays.dart` e textos.

## Testes

| Verificação | Tipo | Resultado |
|---|---|---|
| Conferência (30 testes novos) | servidor simulado | 30 aprovados |
| Suíte equivalente ao CI | servidor simulado | **491 aprovados** (eram 461) |
| Imagens de referência | simulação | 6 aprovadas |
| Contrato, com OSRM e base de São Paulo locais | **execução real** | 11 aprovados (1 novo) |
| Backend, `./mvnw verify` | execução real local | 287 unitários e 195 de integração aprovados; 4 pulados (exigem OSRM) |
| Formatação e `flutter analyze` | — | sem problemas |
| Build debug Android e iOS (simulador) | — | ✓ / ✓ |
| Aparelho físico | — | não executado (US-1211) |

- **Real:** três encomendas no mesmo endereço, escolha do local de cada uma, uma separada e duas confirmadas: 2 paradas e
  3 encomendas na rota. Depois disso, o lote recusa nova escolha.
- **Simulado:** perda de resposta, falha na segunda escrita, outro aparelho, troca de conta, 422 e 503. Também 500
  linhas, 320 e 430 pontos, texto a 200%, claro e escuro, alvos de 48 pontos, semântica e movimento reduzido.
- **Falhas no caminho:** 6 testes antigos esperavam os textos e o fluxo anteriores e foram ajustados. Um deles esperava
  que a linha retirada sumisse; o documento pede o contrário. O contrato passou de 30 autenticações por minuto e recebeu
  429; dois casos passaram a dividir uma conta sintética. O limite do servidor não mudou.

## Pendências e limites

- **US-1218, prioritária, backend:** o `GET` pode dizer "aberto" antes de um `POST` de confirmação concluir. Exige teste
  concorrente e decisão técnica antes de mudar o contrato.
- **US-1206 parcial:** falta o pino (014-B).
- **`SNAP_FLAG`:** se a resposta do `PUT` se perder, o aviso de ponto longe da rua se perde também; o `GET` não o traz.
- **Separar não tem "desfazer"** no app. Para rejuntar, só refazendo pelo texto.
- **Memória:** se o sistema encerrar o app durante uma dúvida, o rascunho e o bloqueio somem.
- **US-1211** e **US-1212** seguem abertas.

## Decisões necessárias

- **CTO:** revisar a 014-A; decidir a abordagem da US-1218.
- **PO:** push e merge; provedor de mapa para a 014-B; aparelho e etiquetas; aceite da ADR-0010.

## Próxima ação

Revisão do CTO. Commits: `25bc50b` app e testes · `36ccd9f` contrato · documentação em seguida.
