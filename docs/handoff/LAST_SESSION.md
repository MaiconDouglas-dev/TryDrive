# HANDOFF — CHATGPT CTO · 014-B.2-R1, aceite e validação física

_Sessão de 2026-12-26 · branch `feat/014-b2-mapa-real`, código em `4fb2cf1` · **só local**: sem push, PR ou merge. Uma
correção de código, autorizada pelo PO. Dados sintéticos; consumo da Stadia ainda não conferido no painel._

## Situação

**O CTO aprovou tecnicamente a 014-B.2-R1 para avançar à validação física interna** (26/12/2026). O aceite não cobre
despesas, conta, publicação, piloto ou 3.3. **O mapa real abre no simulador iOS** depois de uma correção
(seção própria). **A validação física não começou:** está impedida pelos itens abaixo. A 014-B.2 e
a US-1206 continuam abertas.

## Verificado nesta sessão, sem serviços externos

| Item | Resultado |
|---|---|
| HEAD | `a3fc329` ao rodar os testes, com `734b77e` contido; nada pendente no Git |
| Regressões, uma a uma | 14 de 14 passam; as duas suítes somam 44 aprovações (log por teste no pacote) |
| Backend, banco e OSRM locais | sobem e respondem |
| Exposição do backend | por padrão ele aceita conexões da rede local. Com `SERVER_ADDRESS=127.0.0.1` só o Mac acessa, e a rede é recusada; o roteiro passa a usar isso |
| `config/map.local.json` | ausente naquele momento; depois preenchido pelo PO. Ignorado pelo Git |
| Aparelhos físicos | nenhum Android ou iPhone conectado |

## Autorização e impedimentos

**O PO autorizou em 26/12/2026** o uso da Stadia (avaliação interna, US$ 0, dados sintéticos) e do aparelho físico. **O PO só
tem iPhone.** Seguem impedindo a matriz física:

1. **Assinatura:** o Mac não tem certificado de desenvolvimento da Apple, e o projeto não tem equipe definida.
2. **Caminho até o backend:** no iPhone, `localhost` é o próprio telefone, e o app só aceita HTTP para host local. Não há
   endereço HTTPS de desenvolvimento autorizado. A API não foi publicada, e as restrições de transporte não mudaram.
3. **Conexão:** nenhum iPhone detectado no Mac.
4. **iOS 15.5:** falta a confirmação do PO.

**Opções**

| Opção | O que cobre | O que falta |
|---|---|---|
| A. Simulador iOS com a Stadia real (**feita**) | chave no cabeçalho, estilo, blocos, créditos e o redirecionamento no iOS, com servidor e banco locais | nada. Não conta como aparelho físico |
| B. Android emprestado por USB | a matriz inteira, no roteiro atual | aparelho |
| C. iPhone do PO | a matriz inteira no iOS | assinatura e **decisão do CTO** sobre o caminho HTTPS |

## Stadia real no simulador iOS (opção A), 26/12/2026

iPhone 18 Pro simulado, iOS 27.3, app de depuração com `4fb2cf1`, rede do Mac, servidor e banco locais, endereços sintéticos.

**Defeito encontrado e corrigido.** Na primeira tentativa o mapa não abriu. `StadiaMapSource._get` tipava o retorno como
`Response<Object?>`; com tipo diferente de `dynamic` ou `String`, o Dio troca o formato pedido (texto) por JSON. A Stadia
declara `application/json`, o estilo chegava convertido e o app o recusava. Os provedores de teste não declaravam o tipo, por
isso não acusavam; agora declaram. **7 testes falham no código anterior** e passam com a correção (uma linha). Etapa da
falha: estilo. Nada tinha sido gravado, e a correção pelo texto continuava disponível.

| Verificação | Resultado |
|---|---|
| Chave no cabeçalho, pedido direto | bloco 200 com chave, 401 sem; estilo, fontes e imagens 200 |
| Origem dos recursos | todos em `https://tiles.stadiamaps.com`; nenhum redirecionamento |
| Mapa em tema claro e escuro | abre com ruas e nomes; cerca de 2 s na primeira vez e 1,4 s nas seguintes (leitura da tela, aproximado) |
| Créditos | texto visível; o botão de informação abre três créditos tocáveis (Stadia Maps, OpenMapTiles, OpenStreetMap). Os links não foram abertos |
| GPS | nenhum pedido de permissão |
| Pino | A escolhido, arrasto manteve a escolha, B substituiu A com um só pino |
| Informação | tocar em "i" desfez a escolha e desativou o botão, sem gravar |
| Segunda entrega | uma gravação: versão 0 → 1, só a linha 2 com local manual |
| Cancelar | com ponto escolhido na linha 1, nada foi gravado |
| Logs | chave, endereço e URL de bloco: nenhuma ocorrência no log do app; chave ausente no log do servidor |

**Não verificado nesta rodada:** consumo de créditos (só no painel do PO), sem rede com a Stadia, pinça, toque duplo,
confirmação imediata após o toque, texto 200%, menos movimento, leitor de tela, Android com a Stadia. Parte disso foi coberta
na R1 com provedor sintético. O rótulo do botão de informação do SDK está em inglês ("About this map") no leitor de tela.

Validações: `flutter analyze` limpo; 633 testes do app; teste nativo de alcance da chave aprovado no simulador iOS. Teste
nativo no Android e testes de contrato não repetidos (a mudança é só a leitura do estilo).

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

1. PO: ler no painel da Stadia os créditos usados em 26/12/2026 e confirmar o iOS 15.5.
2. CTO: revisar a correção do estilo.
3. CTO: decidir entre B e C para a matriz física e, na C, qual caminho HTTPS é aceitável.

Limites conhecidos e detalhes das correções: `SESSION_2026-12-26_CTO_REVIEW_014_B_2_R1.md`.
