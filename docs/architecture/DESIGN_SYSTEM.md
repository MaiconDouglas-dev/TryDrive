# Design system do app (Fase 3)

_Criado no ciclo 3.1.2 (CTO REVIEW 008, 2026-12-17). Identidade visual **provisória**: nome, marca e paleta podem mudar
sem afetar telas (tudo sai dos tokens). Código: `apps/mobile/lib/core/design/` (importe só `design.dart`)._

## 1. Princípios
- Simplicidade e consistência no estilo dos apps nativos da Apple; praticidade operacional no estilo do Waze;
  identidade própria (nada de interface, asset ou marca de terceiros).
- Poucos elementos por tela, uma ação principal destacada, listas agrupadas, fundos sólidos, painéis inferiores
  contextuais. Verde-limão só onde há ação ou estado importante.
- Evitar: excesso de cards, gamificação, 3D decorativo, gradientes, neon, glassmorphism, sombras pesadas, animações longas.
- Nenhuma cor, tamanho ou raio solto nas telas: tudo vem dos tokens ou do tema.

> A imagem de referência citada nas CTO REVIEW 008 e 009 **ainda não chegou ao repositório**. No 3.1.3 procurei o
> arquivo na máquina: o único candidato (`Mobile app design.jpeg`, em Downloads) é um mockup de terceiros de outro
> produto, não as oito telas do TryDrive, e não foi copiado. Destino quando chegar:
> `docs/design/references/trydrive-approved-v1.<extensão original>`. Até lá vale a especificação textual das revisões.

**Telas de conta (3.1.3):** coluna única, título grande alinhado à esquerda, campos empilhados, ação principal em
verde-limão com texto escuro, ações secundárias como texto; botões Apple/Google secundários (contorno) e só quando
configurados; largura máxima de 440 pt em telas largas; mensagens de erro inline acima da ação principal.

## 2. Tokens (`tokens.dart`)
### Cores
| Token | Escuro | Claro | Uso |
|---|---|---|---|
| background | `#0D0D0F` | `#F5F5F7` | fundo das telas (igual ao da splash) |
| surface | `#1C1C1E` | `#FFFFFF` | listas agrupadas, campos |
| surfaceElevated | `#2C2C2E` | `#FFFFFF` | painéis inferiores, diálogos |
| primary (lime) | `#C6F432` | `#C6F432` | fundo do botão principal, marca |
| onLime | `#111113` | `#111113` | texto e ícones sobre o verde-limão |
| textPrimary | `#FFFFFF` | `#111113` | texto |
| textSecondary | `#A1A1AA` | `#606066` | texto secundário |
| accentText | `#C6F432` | `#4A6B00` | links e destaques como **texto** |
| success | `#34C759` | `#1E7F35` ¹ | |
| warning | `#FF9F0A` | `#A35100` ¹ | |
| error | `#FF453A` | `#C8102E` ¹ | |
| outline | `#8E8E93` ² | `#8A8A90` | setas, borda de botões secundários |
| fieldOutline ³ | `#6C6C70` | `#929296` | borda de campos em repouso (foco: 2 px no destaque) |
| separator | `#38383A` | `#E3E3E8` | divisórias (decorativas) |

¹ **Ajuste de contraste** (a revisão pediu): no claro, os valores pedidos (`#34C759`, `#FF9F0A`, `#FF453A`) dão 2,2; 2,1
e 3,4 contra o fundo e não servem como texto. Os ajustados passam de 4,5:1. O verde-limão sobre branco dá 1,28, por
isso o texto de destaque no claro é oliva (`#4A6B00`, 5,7:1). ² `#636366` dava 2,8:1 contra o fundo escuro.
³ **3.1.4 (CTO REVIEW 010, M2 — "menor peso visual das bordas"):** borda de campo mais leve, ainda ≥ 3:1 com a
superfície do campo: escuro 3,25:1 sobre `#1C1C1E`, claro 3,10:1 sobre branco (WCAG 1.4.11). Nenhuma imagem de
referência foi fornecida para `docs/design/references/`; os ajustes seguem o texto da revisão.

### Contraste (WCAG, calculado)
| Par | Razão | Mínimo |
|---|---|---|
| texto escuro sobre botão verde-limão | 14,7 | 4,5 |
| textos dos dois temas sobre fundo e superfície | ≥ 4,5 | 4,5 |
| sucesso/aviso/erro/destaque (claro, ajustados) | 4,7 / 5,2 / 5,4 / 5,7 | 4,5 |
| borda de campo `fieldOutline` (claro sobre branco / escuro sobre superfície) | 3,1 / 3,25 | 3 (componente) |

O teste `textContrastGuideline` do Flutter roda sobre o catálogo inteiro nos dois temas.

### Tipografia
Fonte do sistema (San Francisco no iOS, Roboto no Android). Nenhum arquivo de fonte é distribuído.
Large Title 34 · Title 28 · Headline 22 · Section 20 · Body 17 · Secondary 15 · Caption 13. O tamanho escolhido pelo
usuário no sistema é respeitado (testado até 2x).

### Espaço, raio, toque e movimento
- Espaçamento: 4, 8, 12, 16, 20, 24, 32, 40, 48 (`TdSpace`); margem de tela 24.
- Raio: pequeno 10 · controles 14 · grupos 18 · painéis inferiores 26 (`TdRadius`).
- Área mínima de toque: 48 (cobre 44 pt do iOS e 48 dp do Android).
- Movimento: 150 / 220 / 300 ms (`TdMotion`); **zero** quando o sistema pede para reduzir movimento
  (`TdMotion.of`, e a navegação troca a transição por nenhuma).

### Quando usar movimento

Cada interação precisa responder a uma pergunta do entregador. A ação ocorre ao soltar o botão, sem esperar
a animação. Durante o deslocamento, a interface deve permanecer estável. Nenhuma ação exige precisão ou um
gesto escondido como única opção. Com movimento reduzido, manter texto, estado e alternativa por toque.

**Implementado no ciclo 3.1.4**

- **Botão elástico.** O botão principal encolhe até 97% ao pressionar (150 ms) e volta com leve elasticidade
  ao soltar ou cancelar (220 ms). A área de toque permanece a mesma. Arrastar para rolar não confirma a ação.
  Manter os botões destrutivos sóbrios e respeitar a preferência de vibração.
- **Botão que vira progresso.** Enquanto a operação estiver em andamento, o botão preserva o rótulo,
  mostra a espera no próprio controle e bloqueia outro envio. Com movimento reduzido, usar uma ampulheta
  estática e anunciar o carregamento. Só exibir uma porcentagem se houver progresso mensurável.

- **Busca que abre.** Na conferência (3.2.4), a lupa vira o campo no cabeçalho, já com foco. "Fechar busca" e o voltar do
  aparelho encerram só a busca, e a lista volta à posição em que estava. Com movimento reduzido, painéis abrem sem animação.

**Planejado para os fluxos correspondentes**

| Interação | Onde e por quê | Critério de uso |
|---|---|---|
| Menu que nasce do botão | Ao adicionar uma parada (3.2), escolher digitar, colar ou ler etiqueta sem sair da lista. | Abrir junto ao botão, apenas com opções disponíveis. Manter os atalhos principais visíveis na tela inicial. Ao fechar, devolver o foco ao botão. |
| Carregar e revelar | Na leitura da etiqueta (3.2.2), revelar o endereço para conferência assim que o reconhecimento local terminar. | Manter o enquadramento estável. Em caso de falha, oferecer digitação. Nunca atrasar o resultado para completar uma animação. |
| Aba deslizante | Em mapa e otimização (3.3), alternar entre o resumo e a lista de paradas sem perder a região do mapa. | Painel inferior com posições definidas, alça, botão de expandir/recolher e estado anunciado ao leitor de tela. |
| Balão com peso | No mapa (3.3), associar o endereço e o número da parada ao marcador selecionado. | O balão se acomoda uma vez junto ao pino, sem oscilar com o GPS nem cobrir a próxima manobra. Fechar ao trocar a seleção. |
| Segurar para confirmar | Na execução (3.4), evitar marcar uma entrega por engano, com o veículo parado. | Exibir instrução e avanço. Soltar antes do fim cancela. Oferecer confirmação por toque em duas etapas e uma alternativa acessível. Preservar a reautenticação de conta. |

Validar os dois temas, texto ampliado, toque cancelado, leitor de tela e movimento reduzido em cada fluxo.
Testar em aparelho físico antes de aprovar o uso em campo.

## 3. Temas (`theme.dart`)
`TdThemes.light()` e `TdThemes.dark()` montam o `ThemeData` (Material 3) com os tokens, e `TdTheme` (`ThemeExtension`)
expõe as cores que o `ColorScheme` não tem. O app usa o modo **Claro** por padrão, mesmo em aparelhos no modo
escuro. Em **Ajustes → Aparência**, o usuário pode escolher **Claro**, **Escuro** ou **Igual ao sistema**.
A escolha fica no aparelho e é lida antes do primeiro quadro do Flutter. Se estiver ausente, inválida ou
indisponível, o app abre no modo claro. Diálogos usam o componente adaptativo
(alerta do iOS no iPhone); transições de tela são as nativas de cada plataforma (gesto de voltar no iOS, voltar
preditivo no Android). Não usamos um tema Cupertino separado: o mesmo visual nas duas plataformas, comportamento nativo.

## 4. Componentes (`components/`)
| Componente | Estados cobertos |
|---|---|
| `TdPrimaryButton` | normal, pressionado, desabilitado, carregando (com rótulo para leitor de tela), vibração leve ao tocar; `focusNode` opcional (3.2.1: o menu "Adicionar parada" devolve o foco ao botão) |
| `TdSecondaryButton`, `TdTextButton`, `TdIconButton` | idem; ícone exige rótulo acessível; `TdSecondaryButton(destructive:)` usa a cor de erro (nunca o verde-limão) para ações irreversíveis |
| `TdTextField`, `TdPasswordField` | foco (borda de destaque 2 px), erro abaixo do campo, desabilitado; senha sem sugestões e com mostrar/ocultar. Desde o 3.2.1: várias linhas (`minLines`/`maxLines`, rótulo no topo), texto de ajuda de até 3 linhas, capitalização, `onChanged` e `focusNode` |
| `TdGroupedSection`, `TdSettingsTile` | cabeçalho anunciado como título, valor à direita (até 45% da largura), destrutivo; sem `onTap` = informativo, sem seta |
| `TdGroupedRow` | mesma aparência da seção agrupada, uma linha por vez, para listas longas construídas sob demanda |
| `TdChoiceTile` (3.1.4) | escolha única com marca à direita; anunciado como selecionado/não selecionado |
| `TdSwitchTile` (3.1.4) | interruptor nativo de cada plataforma |
| `TdHapticsScope` (3.1.4) | liga/desliga a vibração dos componentes (Ajustes → Sons e vibrações) |
| `TdScreenHeader` | título grande como cabeçalho |
| `TdLoadingIndicator`, `TdInlineMessage`, `TdErrorView` | carregando, sucesso, aviso, erro, tentar de novo; anunciados ao aparecer |
| `showTdConfirmDialog`, `showTdBottomSheet` | diálogo adaptativo; painel com alça, safe area e teclado |
| `TdBrandMark` | marca provisória; a mesma geometria gera as splashes nativas |

**Ações em linhas de lista** (3.1.4): o botão de ação vai **abaixo** do texto, não à direita — à direita não cabia
em 320 pt com texto 2,0× (o teste de responsividade de Ajustes pegou isso).

**Catálogo:** `Ajustes → Desenvolvimento → Ferramentas de desenvolvimento → Catálogo de componentes` (saiu da tela de
entrar no 3.1.4), só em `dev` e fora de builds de release
(a rota nem existe nos outros ambientes). Os golden tests (`test/design/goldens/`) fixam o catálogo nos dois temas.

## 5. Splash e marca
- Android: `launch_background` (até o Android 11) e API oficial de splash (12+), claro/escuro por `values-night`.
- iOS: `LaunchScreen.storyboard` com cor nomeada clara/escura e `LaunchImage` gerada pelo app
  (`flutter test tool/render_brand_mark_test.dart`).
- A abertura nativa segue o sistema. O primeiro quadro do Flutter (`StartScreen`) mantém a marca e usa o tema
  do app, que pode ter um fundo diferente.
- Trocar a marca: editar `BrandMarkPainter` e os vetores Android (`drawable/brand_mark.xml`, `splash_icon.xml`) e
  regenerar a imagem do iOS.

## 6. Responsividade e acessibilidade (testes)
- Larguras 320, 360, 375, 390, 412 e 430 pt, com texto 1x e 2x, sem estouro (`test/design/accessibility_test.dart`).
- Diretrizes automáticas: área de toque Android e iOS, rótulos de toque, contraste de texto.
- Safe area em todas as telas; teclado aberto testado; leitores de tela: cabeçalhos, regiões anunciadas, rótulos.

## 7. Pendências
- Comparar com a imagem de referência quando ela chegar; identidade e nome definitivos (PO).
- Medir em aparelho físico (contraste ao sol, toque com luva, 120 Hz) no beta.
