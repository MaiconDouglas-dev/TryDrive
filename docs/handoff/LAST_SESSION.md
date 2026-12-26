# HANDOFF — CHATGPT CTO · 014-B.2-R1, aceite e validação física

_Sessão de 2026-12-26 · branch `feat/014-b2-mapa-real`, código em `734b77e` · **só local**: sem push, PR ou merge. Nenhum
código mudou nesta sessão. US$ 0, nenhuma conta ou chave._

## Situação

**O CTO aprovou tecnicamente a 014-B.2-R1 para avançar à validação física interna** (26/12/2026). O aceite não cobre
despesas, conta, publicação, piloto ou 3.3. **A validação física não começou:** está impedida pelos itens abaixo. A 014-B.2 e
a US-1206 continuam abertas.

## Verificado nesta sessão, sem serviços externos

| Item | Resultado |
|---|---|
| HEAD | `a3fc329` ao rodar os testes, com `734b77e` contido; nada pendente no Git |
| Regressões, uma a uma | 14 de 14 passam; as duas suítes somam 44 aprovações (log por teste no pacote) |
| Backend, banco e OSRM locais | sobem e respondem |
| Exposição do backend | por padrão ele aceita conexões da rede local. Com `SERVER_ADDRESS=127.0.0.1` só o Mac acessa, e a rede é recusada; o roteiro passa a usar isso |
| `config/map.local.json` | ausente; o caminho está ignorado pelo Git |
| Aparelhos físicos | nenhum Android ou iPhone conectado |

## Impedimentos

1. **Aparelho:** nenhum celular conectado.
2. **Autorização do PO:** falta a autorização expressa para usar a Stadia e o aparelho físico.
3. **Chave:** falta a configuração local, feita pelo PO. Nunca em conversa, captura ou pacote.
4. **iOS 15.5:** falta a confirmação do PO. Não impede o Android.
5. **iPhone, se vier primeiro:** faltam assinatura e um caminho HTTPS até o backend. O Android por USB dispensa os dois.

## Matriz da validação física

Commit: — · Aparelho: — · Sistema: — · Versão do app: — · Conexão: —

| Cenário | Critério | Resultado |
|---|---|---|
| Abertura em tema claro e escuro | mapa real, créditos e links acessíveis, sem pedir GPS; tempo e créditos registrados | impedido |
| Segunda entrega | só ela muda; um PUT, uma versão; primeira conferida após recarregar | impedido |
| Pino A, toque em B, confirmação imediata | A nunca gravado; depois de B visível, um envio de B | impedido |
| Toques rápidos em B e C | pino visível e ponto salvo são os da última escolha válida | impedido |
| Arrastar, pinça, longe, informação, toque duplo | não gravam nem escolhem; escolha desfeita desativa o botão. Observar se a pessoa percebe | impedido |
| Voltar, cancelar, troca de conta | nenhuma gravação da tentativa descartada | impedido |
| Sem rede no início e durante | separar cache de carga nova; testar área não carregada, retorno e nova seleção | impedido |
| Acessibilidade | texto 200%, menos movimento, leitor de tela, chegar a Cancelar, correção pelo texto | impedido |
| Privacidade | evidência sem credencial, endereço, coordenada, URL ou número de bloco | impedido |

Se o mapa real não carregar, registrar só a etapa e a categoria (autenticação, rede, estilo, bloco ou renderização). Não abrir a
lista de destinos da chave por tentativa.

## Próxima ação

1. PO: autorizar a Stadia (avaliação interna, US$ 0) e o aparelho físico; confirmar o iOS 15.5.
2. PO: preencher `apps/mobile/config/map.local.json` a partir de `map.example.json` e conectar um Android com depuração USB.
3. Claude: executar a matriz com dados sintéticos, com o PO fazendo os gestos.

Limites conhecidos e detalhes das correções: `SESSION_2026-12-26_CTO_REVIEW_014_B_2_R1.md`.
