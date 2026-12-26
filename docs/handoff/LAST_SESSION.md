# HANDOFF — CHATGPT CTO · 014-B.2-R1, destino da chave e troca do pino

_Sessão de 2026-12-26 · branch `feat/014-b2-mapa-real`, sobre `b40211c` · **só local**: sem push, PR ou merge. Servidor,
contrato, banco e cliente gerado não mudaram. US$ 0, nenhuma conta, chave fictícia e endereços de teste._

## Situação

**As duas correções estão prontas e testadas (`734b77e`).** Faltam a chave real da Stadia e o celular físico, então **a US-1206
continua aberta**. O mapa segue desligado para quem não tem chave local.

## 1. A chave só vai ao provedor

**Causa:** `setHttpHeaders` vale para todo pedido do SDK. Na base, com dois destinos locais, a outra origem recebeu a chave
em 11 pedidos no Android e 6 no iOS, na primeira abertura do mapa.

**Correção:** o mapa nasce com um estilo vazio, sem nada remoto. O app instala a chave com filtro pela origem exata
(`setCustomHeaders`) e só então carrega o estilo. Se o SDK recusar o filtro, o mapa não abre. Ao sair, a chave é apagada do
SDK; um mapa antigo não apaga a do novo. O cliente HTTP do app deixou de seguir redirecionamentos.

| SDK nativo, dois destinos no próprio aparelho | Emulador Android | Simulador iOS |
|---|:---:|:---:|
| Recurso direto de outra origem (blocos e imagens do estilo) | sem chave | sem chave |
| Redirecionamento para outra porta e para outro nome de host | sem chave | sem chave |
| Redirecionamento dentro da mesma origem | com chave | **sem chave** (não vaza; o bloco falharia) |
| Troca de tela, 8 aberturas e saídas rápidas, provedor com erro | 0 chaves fora | 0 chaves fora |
| Mapa novo desenha depois de o antigo sair | ✅ | ✅ |

Pedidos de um mapa que está fechando podem sair já sem chave. O cliente HTTP do app foi provado à parte, com dois servidores
locais: o destino do redirecionamento não recebeu nenhum pedido.

## 2. Um toque novo invalida o ponto anterior

- O ponto anterior e o pino dele saem quando o dedo sai do mapa, antes de o SDK avisar o toque.
- O ponto novo só vale depois da consulta **e** do pino aplicado.
- Erro do SDK, zoom insuficiente, coordenada inválida, falha do pino ou troca de estilo deixam o botão bloqueado até uma
  nova escolha.
- Resposta atrasada é descartada, inclusive quando o estilo volta na mesma instância.
- O botão confere na hora se o ponto mostrado ainda é o atual.
- **Mudança visível:** toque duplo, toque longo ou o botão "i" do mapa também desfazem a escolha. Arrastar e pinçar não.

## Regressões escritas antes da correção

Rodadas sobre `b40211c`: **14 falharam**, 7 da chave e 7 do pino. Depois da correção, todas passam. Os testes do pino usam o
adaptador e o plugin reais sobre um SDK simulado; consulta e pino respondem quando o teste manda, sem espera fixa.

## Validação

| Verificação | Resultado | Evidência |
|---|---|---|
| `flutter analyze` | sem avisos | log |
| App | 627 testes (eram 610) e 6 goldens | log |
| `integration_test/map_key_scope_test.dart` | passa no Android e no iOS; falha na base nos dois | log |
| Builds | APK debug e app do simulador iOS | log |
| Emulador, app completo e servidor local: tocar em B e confirmar em seguida | nada gravado; depois, um ponto, uma versão, primeira linha intacta | relato manual |
| Simulador iOS: trocar A por B | um pino só, em B; a gravação não foi repetida | relato manual |
| Logs do Android | chave ausente | contagem manual |
| Contrato com o servidor | não executado: envio e reconciliação não mudaram | — |

## Decisões e registros

- **iOS 15.5:** exigência do MapLibre. Quem está no iOS 15.0 a 15.4 não consegue instalar o app; o aparelho pode atualizar para
  o iOS 15 mais recente. **O PO precisa confirmar.**
- **Android:** o APK já sai com mínimo API 24 e o build usa JDK 21. Nada mudou no Gradle.
- **Stadia:** só avaliação interna com dados sintéticos. Se ela recusar a chave no cabeçalho, o mapa fica desligado; a chave
  não vai para a URL.
- **Antes de qualquer usuário:** a tela Privacidade precisa citar o provedor e o envio de IP e região; revisar termos e
  guarda do ponto antes de piloto. Validação técnica não é parecer jurídico.

## Limites

- Nada foi testado com a Stadia real nem em celular físico.
- O cache do SDK pode mostrar blocos já baixados com o provedor fora do ar.
- Ligar ou desligar "reduzir movimento" no sistema com o mapa aberto fecha a tela sem gravar. Já era assim (o roteador troca o
  tipo da página) e não foi alterado.
- Ponto que só aparece numa consulta posterior exige nova conferência, mas sem o aviso específico de recuperado.
- Leitor de tela não opera o mapa; a alternativa é corrigir pelo texto.

## Próxima ação

1. CTO: revisar esta correção.
2. PO: confirmar o iOS 15.5; criar a conta grátis da Stadia e pôr a chave em `apps/mobile/config/map.local.json`.
3. PO: conectar um celular Android. Roteiro em `apps/mobile/README.md`. iPhone depois, antes de iOS em piloto.
4. PO: autorizar push e pull request.

Piloto, dados reais e 3.3 continuam sem autorização.
