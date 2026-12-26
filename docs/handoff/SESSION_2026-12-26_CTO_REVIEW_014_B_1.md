# HANDOFF — CHATGPT CTO · 014-B.1, ajuste manual do ponto

_Sessão de 2026-12-26 · branch `feat/014-b1-ajuste-manual`, sobre a `main` em `f0c7bb8` · na `main` pelo PR #4 (`a2814c7`).
Servidor, contrato, banco e cliente gerado não mudaram. Nenhuma dependência, conta ou serviço externo._

## Aceite

**Aprovada tecnicamente pelo CTO em 26/12/2026** (código `9df9ba3`, documentos `2eda59d`). O PO autorizou o push e o pull
request. O aceite não inclui o merge, a 014-B.2 nem a liberação do piloto.

## O que foi feito

- **Seletor substituível:** `mapSurfaceProvider` (`location_picker_screen.dart`) desenha o mapa e devolve um toque. É nulo no
  app, e por isso **"Ajustar no mapa" não aparece para ninguém**. O seletor simulado só existe nos testes.
- **Tela do ajuste:** endereço e número à vista, "Usar este ponto" e "Cancelar". O mapa abre no local atual ou no primeiro
  candidato, mas isso só enquadra: sem toque, o botão fica desligado. Não pede GPS.
- **Linha já localizada:** com mapa configurado, tocar nela abre o painel com ajuste, correção pelo texto e retirada.
- **Referência de quando o mapa abriu:** `PointRequest` guarda a etapa da sessão, o lote, a versão e a linha. Mudou a conta ou
  o rascunho: o ponto é ignorado. Mudou a lista: nada é enviado e o app pede nova conferência.
- **Uma decisão a mais, não outra máquina de estados:** `PlacePoint` usa o mesmo `_decide` dos candidatos. O pedido leva
  `lat`, `lng`, `version` e `remember: false`, sem `candidateRank` nem `entrance`.
- **Precisão:** `DeliveryPoint` arredonda para 6 casas **antes** do envio. O valor pedido é o gravado; a câmera nunca é
  comparada bruta. Só reconhece com origem e estado manuais, na linha certa.
- **Resposta perdida:** consulta o lote, sem reenviar. Se a versão ainda é a mesma, o app diz que não dá para saber, em vez de
  afirmar que falhou. Se o pedido atrasado gravar depois, a versão recusa um segundo ponto feito sobre a lista antiga.
- **Aviso de distância:** preso ao ponto que o causou; some quando ele muda, aqui ou em outro aparelho.

## Critério de aceite

| Critério | Prova |
|---|---|
| Duas linhas: ajustar a segunda preserva a primeira | teste de tela e contrato com o servidor real |
| Um único pedido, com a versão conferida | teste de tela, inclusive toque duplo |
| O lote volta com o local manual correto | contrato real, com ponto de mais de 6 casas |
| Lista mudou com o seletor aberto: pedido descartado | teste de tela; se o app ainda não sabe, o servidor recusa pela versão |
| Cancelar ou voltar: zero gravações | teste de tela |

## Validação

| Verificação | Resultado |
|---|---|
| `flutter analyze` | sem avisos |
| App | 595 testes (eram 570) e 6 goldens, sem atualizar imagens |
| Contrato com servidor e OSRM locais | 13 aprovados (1 novo: ponto na segunda linha, versão antiga, lat/lng trocadas fora da área) |
| Falhas introduzidas de propósito | 7 de 7 detectadas; duas escaparam na primeira rodada e os testes foram reforçados |
| Acessibilidade | 320 pt, texto 200%, claro e escuro, sem animação |
| Log do servidor | sem endereço, coordenada nem chave |
| `./mvnw verify` e builds nativos | não executados: servidor e código nativo não mudaram |

Os testes foram escritos junto com a implementação, não antes; as falhas propositais cobrem essa diferença.

## Limites

- Não há mapa: gestos, crédito na tela, carregamento, leitor de tela sobre o mapa e desempenho ficam para a 014-B.2.
- Se a resposta se perde, o aviso de distância também: o lote não o devolve para ponto manual (igual aos candidatos).
- Acesso ou entrada (`entrance`) e guardar o local para a próxima vez (`remember`) não são oferecidos.
- A US-1206 continua aberta. O piloto continua não liberado.

## Provedores de mapa

`docs/research/MAP_PROVIDERS.md`: **Stadia Maps** (hospedado; grátis só para teste, US$ 20/mês em uso comercial) ou
**Protomaps** em servidor próprio (dados abertos, melhor privacidade, operação nossa). Recomendo Stadia no alpha interno e
avaliar Protomaps antes do piloto.

## Decisões pendentes

1. PO: autorização do merge da 014-B.1, depois do CI.
2. PO: provedor, orçamento e autorização para conta ou download. Libera a 014-B.2.
3. Da US-1220, antes do piloto: prazo do registro, perda do registro e reinício em aparelho físico.
