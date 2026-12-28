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

## Opção C: iPhone do PO, em preparação

O CTO aprovou a correção do estilo (`4fb2cf1`) e escolheu a opção C. O PO confirmou o **iOS 15.5** e autorizou o acesso HTTPS
privado temporário (US$ 0, dados sintéticos). Decisão e limites: ADR-0012.

| Verificação, 26/12/2026 | Resultado |
|---|---|
| Endpoint HTTPS privado já existente | nenhum; firewall do Mac desligado |
| Backend na rede | porta 8080 recusada pelo IP do Mac |
| Só o celular | IP diferente do autorizado é desligado antes do TLS. Simulado no Mac; falta repetir com outro aparelho |
| Só a API | `/actuator`, documentação, raiz e travessias de caminho devolvem 404 |
| TLS | sem confiar no certificado, recusado; outra autoridade, outro IP e vencido, recusados pelo app |
| Testes detectam confiança frouxa | sim: aceitar qualquer certificado faz 3 deles falharem |
| App no simulador iOS pelo proxy | 401, renovação 200 e nova tentativa 200, todos pelo HTTPS privado |
| Encerramento | porta 8443 fechada; nenhum processo restante |
| Release | sem texto de rede local, Bonjour ou exceção de transporte no Info.plist |
| App | análise limpa; 640 testes (633 + 7) |

**Falta para a matriz física:** certificado de desenvolvimento da Apple, iPhone conectado e em Modo de Desenvolvedor, IP do
iPhone na mesma rede Wi-Fi. São passos do PO.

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

## Primeira rodada no iPhone do PO, 28/12/2026 (parcial, pausada pelo PO)

iPhone 15 Pro, iOS 27.4 beta, depuração, `89c7205`, HTTPS privado, dados sintéticos. A linha de comando não consegue iniciar o
app neste iOS; pelo Xcode funciona. O tempo e os itens "relato" vêm do PO, sem instrumento.

| Item | Resultado |
|---|---|
| Conta criada pelo iPhone, através do HTTPS | sim (servidor) |
| Mapa em tema claro e escuro | abre; menos de 1 s (relato) |
| Pedido de localização | nenhum (relato) |
| Cancelar | nada gravado: versão 0, as duas linhas em revisão (banco) |
| Porta 8080 pela rede | recusada (medido no Mac) |
| Links dos créditos | **em aberto:** no tema claro só o OpenStreetMap abriu; no escuro, só Stadia e OpenMapTiles (relato). Causa desconhecida |
| Ponto sugerido | o PO esperava ver um marcador ao abrir; hoje o pino só aparece após o toque. Proposta na US-1224 |
| Segunda entrega, trocas rápidas, gestos, sem rede, acessibilidade, recusa da rede local, segundo aparelho, créditos da Stadia | não executados |

A 014-B.2 e a US-1206 continuam abertas.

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

1. PO: criar o certificado no Xcode, conectar o iPhone e ler os créditos da Stadia de 26/12/2026 no painel.
2. Claude: instalar o app, abrir o proxy só para o iPhone e executar a matriz com o PO.
3. Ao terminar: fechar o proxy, apagar o certificado e confirmar a porta fechada.

Limites conhecidos e detalhes das correções: `SESSION_2026-12-26_CTO_REVIEW_014_B_2_R1.md`.
