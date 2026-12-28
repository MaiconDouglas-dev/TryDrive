# HANDOFF — CHATGPT CTO · Rota do dia, aviso pelo WhatsApp e desempenho

_Sessão de 2026-12-28 · branch `feat/rota-do-dia-whatsapp`, que parte da `feat/014-b2-mapa-real` e contém a 014-B.2, a R1 e a
ADR-0012. Push autorizado pelo PO; sem PR e sem merge. Dados fictícios._

## Pedido do PO

Avisar o cliente pelo WhatsApp de que a entrega está próxima; telas mais úteis; menos espera e menos memória; saber se dá para
usar satélite. A validação física da 014-B.2 foi pausada (`SESSION_2026-12-28_VALIDACAO_IPHONE.md`).

## O que mudou

| Área | Mudança |
|---|---|
| Início | cartão do dia: entregues, paradas que faltam, próxima parada e "Abrir rota" |
| Rota (`/route/:id`) | progresso, próxima parada em destaque, demais na ordem do servidor e concluídas no fim. Só leitura. A tela diz que a ordem não foi otimizada, salvo versão otimizada |
| WhatsApp | número por encomenda, digitado, só no aparelho; abre a conversa com a mensagem pronta e a pessoa envia (ADR-0013) |
| Espera | a rota é pedida já no início e abre sem carregamento; a sessão começa a ser lida antes; respostas do servidor comprimidas |
| Memória | lista da rota só monta o que aparece; o leitor de etiquetas é liberado ao sair |

Dependência nova: `url_launcher` (oficial do Flutter). API, banco e contrato não mudaram; no servidor, só a configuração de
compressão.

## Defeito encontrado: leitura de etiqueta na versão de lançamento do Android

No APK de lançamento **toda leitura falhava**. O R8 removia os construtores que o ML Kit cria por reflexão. Já existia antes
desta branch (reproduzido antes de qualquer mudança no leitor; as versões de depuração e perfil não passam pelo R8). Uma regra em
`proguard-rules.pro` corrige; confirmado no emulador, onde o reconhecimento passou a rodar. **O CI não executa o APK de
lançamento**, por isso não acusou (US-1223).

## Medições

Emulador Android (API 37) no Mac, APK de lançamento, base `89c7205`. Servem para comparar, não para prever um celular.

| Medida | Antes | Depois |
|---|---|---|
| Do ícone à tela de entrada utilizável (mediana, n = 10 cada, alternadas) | 636 ms (548 a 841) | 589 ms (482 a 659) |
| Memória parada na tela de entrada | 106 MB (103 a 108) | 108 MB (108 a 109): **não caiu** |
| Memória no início, depois de ler uma etiqueta (n = 2) | 120 MB | 113 a 114 MB |
| Rota de 20 paradas na rede | 12.376 bytes | 1.561 bytes |

O ganho de abertura é pequeno e as faixas se cruzam. Boa parte da memória parada é do motor do Flutter e de arquivos que o
sistema pode descartar. O APK único tem 84 MB porque leva bibliotecas de três arquiteturas; o App Bundle da loja separa isso.

## Satélite

A Stadia tem o estilo "Alidade Satellite", mas só a partir do plano Standard (US$ 80 por mês na página de preços, 28/12/2026).
O plano gratuito não inclui. Recomendação: manter o mapa de ruas.

## Validações

| Verificação | Resultado |
|---|---|
| `flutter analyze` | limpo |
| App | 664 testes aprovados (658 sem as imagens de referência) |
| Backend `verify` | 287 unitários e 227 de integração aprovados; 4 pulados, que exigem o OSRM real |
| Contrato contra o servidor local, já comprimindo | 12 aprovados, 1 pulado |
| iOS, simulador, depuração | compila |
| Emulador Android, versão de lançamento | início, rota e painel de aviso; sem WhatsApp, o app avisa e mantém o número digitado |

Telas: `docs/handoff/evidence/rota-do-dia/`.

**Não verificado:** conversa aberta com o WhatsApp instalado (Android e iPhone); as telas novas no iPhone; leitura de uma
etiqueta real no APK de lançamento; TalkBack e VoiceOver.

## Decisões pedidas ao CTO

1. Aceitar a ADR-0013, que muda a regra "não pedir telefone no MVP". A avaliação jurídica continua pendente.
2. Aceitar a compressão no servidor.
3. Incluir no CI uma leitura de etiqueta com o APK de lançamento (US-1223).
4. Marcador do local sugerido no mapa (US-1224), pedido pelo PO no teste do iPhone.
5. Próximo passo: concluir a validação física ou antecipar a 3.3 (melhor ordem), que é o que o PO mais espera do app.
