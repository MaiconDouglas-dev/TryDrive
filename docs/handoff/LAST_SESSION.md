# HANDOFF — CHATGPT CTO · CTO REVIEW 012 (etapa A: bordas do 3.2.1 · etapa B: ciclo 3.2.2)

_Sessão de 2026-12-18 · Branch local `fix/conferencia-3-2-1-bordas`, criada a partir da `main` em `c570f28` (sem
mudança posterior na `main`) · **sem push** (aguarda o PO). Handoff anterior:
`SESSION_2026-12-18_CTO_REVIEW_011_R1.md`. O ciclo 3.2.3 (leitura contínua) **não** foi iniciado._

A etapa A foi concluída e validada antes da etapa B, como pedido. O PO autorizou o 3.2.2 condicionado à aprovação dos
testes da etapa A.

## Etapa A — casos de borda do 3.2.1

### Reproduções (antes, em `c570f28`) e resultado (depois)

Arquivo novo: `apps/mobile/test/features/address_entry/review_edge_cases_test.dart` (10 testes, dados sintéticos).
O "antes" rodou contra o código do app de `c570f28`, com o mesmo teste e o mesmo servidor falso.

| # | Cenário | Antes (`c570f28`) | Depois |
|---|---|---|---|
| A1a | Lote pronto com 2 encomendas; o servidor tira uma linha e a resposta se perde | ❌ confirmação habilitada com a prévia antiga | ✅ bloqueia, consulta o mesmo lote (sem PUT às cegas, sem lote novo), tira a linha do rascunho e exige "Conferi as linhas" |
| A1b | Correção de endereço com resposta perdida | ❌ confirmação habilitada | ✅ texto corrigido entra no rascunho só depois de o servidor mostrar a linha `FIXED`, com nova conferência |
| A1c | Conflito de versão (outro aparelho mexeu no lote) | ❌ confirmação habilitada | ✅ correção pendente ("A correção da linha 2 não foi salva"), reenviada só a pedido ("Salvar correção de novo") |
| A1d | Consulta de conferência falha | ❌ sem opção de conferir | ✅ "Não deu para conferir…" + "Conferir de novo", sem lote novo |
| A1e | Troca de conta durante a conferência, com resposta atrasada | ✅ já coberto (geração da sessão) | ✅ e também por sequência própria de correção/consulta |
| A2a | Remover a única linha do lote | ❌ sem estado vazio | ✅ "Nenhuma encomenda na lista…" + "Adicionar endereços"; sem `POST /routes` nem commit |
| A2b | Servidor antigo dava lote vazio como pronto; tirar todas as linhas, uma por vez | ❌ confirmação habilitada com zero encomendas | ✅ bloqueada no app (defesa dupla com o servidor) |
| A2c | Linha sem grupo + grupo de 3 encomendas no mesmo endereço | ❌ "1 parada" (só `stopGroups`) | ✅ "4 linhas · 2 paradas · 4 encomendas" (`stats.stops`) |
| A2d | Rota escolhida arquivada após a listagem; commit 404; sobra 1 rota | ❌ a rota restante era marcada sozinha | ✅ nenhum destino marcado; exige escolha |
| A2e | Única rota arquivada; lista vazia | ❌ "rota nova" marcada sozinha | ✅ exige tocar em "Nova rota de hoje" |

O dia seguinte já era coberto pela regressão 2d da R1. A escolha de "rota nova" de outro dia agora também conta como
destino invalidado.

Backend, reproduzido com `RouteIT.batchWithoutActiveLinesIsNeverCommitted` em `c570f28`: um lote com a única linha
`IGNORED` vinha `readyToCommit: true`. Depois da correção:
- o lote ganha o bloqueio `NO_ACTIVE_LINES`;
- o commit responde 409 `IMPORT_NOT_READY` com `blockers`, e `committed_route_id` continua nulo;
- um lote válido continua sendo associado normalmente.

### O que mudou

- `ImportBatch`: `hasActiveLines()`, o bloqueio `NO_ACTIVE_LINES` e `isReadyToCommit()` exigem linha ativa. Não muda a
  API: `blockers` já é uma lista de códigos, então não houve regeneração do cliente.
- O controlador ganhou:
  - os estados `PendingCorrection`, `BatchSync` (em dia, conferindo, falhou), `reviewAgain` e `targetInvalidated`;
  - `confirmable`, a única regra de habilitação, usada pela tela e pelo `confirm`;
  - `_syncSeq`, para que respostas antigas não sobrescrevam a intenção atual;
  - `_reconcile`: tira do rascunho as linhas tiradas no servidor (e não as restaura), aplica a correção que o servidor
    gravou, mantém pendente a que ele não gravou, perde a correção por linha quando não há correspondência entre texto
    e número, e exige nova conferência.
- A conferência ganhou o estado vazio, os avisos de conferência, correção pendente e "lista mudou", a contagem por
  `stats.stops` e nenhum destino padrão depois de um destino invalidado.

## Etapa B — ciclo 3.2.2: câmera e OCR local de uma etiqueta

### Decisões técnicas

| Tema | Decisão | Por quê |
|---|---|---|
| Câmera | `camera` 0.12.2 (oficial). Captura em `ResolutionPreset.high`, sem áudio, flash desligado | Integra prévia e foto em Android (CameraX) e iOS (AVFoundation) |
| OCR Android | ML Kit Text Recognition v2 **embutido** (`com.google.mlkit:text-recognition:16.0.1`), por um canal próprio | Funciona sem conexão desde a primeira leitura. A versão do Play Services baixa o modelo no primeiro uso, e leituras antes disso não devolvem nada (documentação oficial) |
| OCR iOS | **Vision** da Apple (`VNRecognizeTextRequest`, `accurate`, `pt-BR`, sem correção de idioma), no mesmo canal | Sem download e sem dependência de terceiros. O ML Kit no iOS custa cerca de 38 MB por script. `pt-BR` foi confirmado no próprio SDK |
| Plugin de OCR de terceiros | não usado | Canal de cerca de 100 linhas por plataforma, sem dependência extra |
| Permissões | `CAMERA` + `NSCameraUsageDescription`. O manifesto remove microfone e armazenamento externo herdados do plugin | A revisão proíbe microfone, galeria e localização. O APK final foi conferido com `aapt2` |
| Context7 | indisponível nesta sessão (o MCP não carregou) | Fatos conferidos na documentação oficial do ML Kit (via web-fetch), no SDK do Vision e no código dos plugins no pub-cache |

### Fluxo

1. "Ler etiqueta" fica na Home vazia e no menu "Adicionar parada". A câmera só é pedida depois do toque.
2. A pessoa toca em "Ler". A foto vai para o cache do app, a câmera é liberada e aparece "Lendo a etiqueta…". O
   resultado aparece assim que fica pronto, sem duração artificial. A transição usa `TdMotion`, que zera com
   "reduzir movimento".
3. A foto é apagada no `finally` (sucesso, falha ou saída). Os resíduos de leituras interrompidas são limpos toda vez
   que a tela abre (`purgeCaptures`: `CAP*.jpg` no cache do Android, `tmp/camera/pictures/CAP_*` no iOS).
4. O parser extrai só campos de entrega e descarta nome, CPF, telefone, NF e rastreio. O texto bruto não é guardado
   nem registrado.
5. Na conferência:
   - Os campos lidos aparecem e as dúvidas são mostradas campo a campo (número, CEP incompleto ou ausente,
     cidade/UF). Nenhuma confiança numérica é exibida e o CEP nunca é inventado.
   - Com mais de um endereço plausível, aparece uma escolha com o papel de cada um (destinatário, remetente, sem
     marcação). Nada é escolhido em silêncio.
   - Botões: "Adicionar à lista" (mesmo `appendLine` da 3.2.1, protegido contra toque duplo; exige que o formulário
     valide), "Editar" (formulário da 3.2.1 preenchido) e "Ler novamente".
6. Nada vai ao servidor antes de "Verificar endereços", e nenhum lote é aberto por leitura.

A câmera é liberada ao sair da tela, ao ir para segundo plano (e reabre ao voltar) e na troca de conta, que descarta
a leitura em andamento e volta para a Home.

Os casos de câmera recusada, recusada sem novo pedido (iOS), restrita ou indisponível têm mensagem própria. Todos
oferecem "Digitar endereço" e mantêm o rascunho. "Abrir ajustes" aparece só quando a permissão foi recusada.

### Evidências

| Verificação | Resultado |
|---|---|
| `flutter analyze` | sem problemas |
| `dart format --set-exit-if-changed` (caminhos da CI + `integration_test`) | 0 mudanças |
| `flutter test --exclude-tags backend` | **302 aprovados** (eram 270), incluindo as 17 regressões da R1 |
| Testes novos | 10 de borda (A), 9 do parser, 13 da tela de leitura (fakes de câmera e OCR) |
| Contrato contra o backend local (`--tags backend`) | **9 aprovados**, incluindo o caso novo de lote vazio |
| Backend `./mvnw -q -B verify` | exit 0 · **291 unitários (2 ignorados) + 199 de integração (4 ignorados: OSRM real), 0 falhas** |
| OCR real (integration_test, etiquetas sintéticas) | iOS 18 Pro sim (Vision) e emulador Android API 37 (ML Kit). Ver `docs/research/LABEL_OCR_BENCHMARK.md` |
| Câmera real do plugin | emulador Android: prévia, foto, leitura, câmera liberada, nenhum `CAP*.jpg` restante. Simulador iOS: caminho "câmera indisponível" |
| `flutter build apk --debug` / `flutter build ios --simulator --debug` | ✓ / ✓ |
| Permissões do APK final | `CAMERA` nova. Sem `RECORD_AUDIO`, `*_EXTERNAL_STORAGE` ou localização |

**Resultado do OCR real** (7 campos do destinatário; mais detalhes no benchmark):

| Etiqueta | iOS | Android |
|---|---|---|
| limpa | 7/7 | 7/7 |
| girada 8° | 7/7 | 7/7 |
| desfocada | 7/7 | 7/7 |
| S/N e CEP incompleto | 7/7 | 7/7 |
| girada 90° | 6/7 (bairro) | 7/7 |
| pouca luz | 7/7 | 6/7 (CEP) |
| ilegível | correto ("não deu para ler") | correto |
| dois endereços | pede escolha | pede escolha |

| Tempo | iOS | Android |
|---|---|---|
| reconhecimento | ~0,45 s (1,0 s na 1ª) | 15–50 ms (0,6 s na 1ª) |
| prévia, 2ª abertura no emulador | — | 74 ms |

### Problemas encontrados pelos testes reais e corrigidos

1. **Foto girada 90° no iOS punha o remetente como destinatário, em silêncio.** Corrigido com a ordenação pela direção
   do texto nas duas plataformas e com a rede de segurança no parser: ordem não confiável derruba a marcação e exige
   escolha.
2. **Exceção do plugin ao liberar a câmera com a prévia na tela.** Só apareceu com a câmera real. A prévia agora sai
   da tela antes de a câmera ser liberada.
3. **Estouro de 49 px com texto 2x durante a leitura.** Corrigido com o layout rolável.
4. **Permissões herdadas do plugin.** Removidas.

### Não validado (sem evidência; não declarar)

- **Câmera física e etiquetas impressas reais.** Não há aparelho físico nesta sessão. O tempo até a prévia num aparelho
  real e o acerto em campo (reflexo, perspectiva, movimento, luz real) ficam pendentes.
- **Leitor de tela (TalkBack/VoiceOver) operado de ponta a ponta.** Há semântica (regiões ao vivo, prévia excluída da
  semântica, `TdChoiceTile` com seleção anunciada), mas não foi exercitada com o leitor ligado.
- **Modo escuro** coberto só em teste de widget (sem overflow), sem captura em aparelho.
- **Sem rede:** o OCR não usa rede nos dois caminhos escolhidos, por desenho. Não foi feito um teste com o aparelho em
  modo avião.

## Riscos e pendências

| Item | Situação |
|---|---|
| Heurística testada só com etiquetas sintéticas | precisa de amostra real autorizada (Mercado Livre, Shopee, Correios) antes do beta |
| Campo errado lido com confiança (ex.: CEP com pouca luz) | aparece e pode ser editado antes de adicionar; o servidor geocodifica e confere |
| Tamanho do APK com o ML Kit embutido | cerca de +4 MB por arquitetura (documentação); medir no build de release |
| US-1209 (retenção de lotes abandonados) | continua aberta para decisão do PO. Cota de 20 lotes e limpeza automática inalteradas |
| Conformidade jurídica (LGPD) da leitura | não declarada; minimização feita por desenho |

## Commits (branch `fix/conferencia-3-2-1-bordas`, sem push)

| Commit | Conteúdo |
|---|---|
| `1d0d63c` | `fix(backend)`: lote sem encomenda ativa não fica pronto nem é associado (A2) |
| `efeb513` | `fix(mobile)`: conferência confiável após resposta perdida, lote vazio e destino invalidado (A1/A2) |
| `401425d` | `feat(mobile)`: leitura de uma etiqueta com câmera e OCR no aparelho (3.2.2) |
| `docs: CTO REVIEW 012…` | este handoff, benchmark de OCR, README, CHANGELOG, backlog, roadmap, contratos, contexto e modelo de ameaças |

## Próximos passos sugeridos (dependem do CTO e do PO)

1. Revisão desta entrega. Se aprovada: push e merge na `main`.
2. Testar num aparelho físico com etiquetas reais autorizadas (tempo, acerto, luz, reflexo).
3. O 3.2.3 (leitura contínua) só com aprovação, sem antecipar mapa, otimização ou execução.
