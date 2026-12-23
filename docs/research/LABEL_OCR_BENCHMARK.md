# Leitura de etiqueta no aparelho: medições (ciclo 3.2.2)

_2026-12-18 · CTO REVIEW 012, etapa B · dados **sintéticos** (endereços de teste, nomes e documentos fictícios)._

## O que foi medido e o que não foi

| Tipo | Situação |
|---|---|
| OCR real no simulador iOS (Vision) e no emulador Android (ML Kit), sobre etiquetas desenhadas pelo teste | ✅ medido |
| Câmera real do plugin no emulador Android (cena virtual): permissão, prévia, foto, leitura, limpeza | ✅ medido |
| Simulador iOS sem câmera: caminho "câmera indisponível" | ✅ medido |
| Câmera física (aparelho real), etiquetas impressas, luz real, movimento | ⏳ **pendente** (sem aparelho físico nesta sessão) |

Compilar ou rodar em simulador **não** valida a câmera física: os números de OCR abaixo vêm de imagens desenhadas
(sem ruído de sensor, foco, reflexo ou perspectiva) e tendem a ser melhores que os de campo.

## Ambiente

- Mac Apple Silicon, Flutter 3.50.3.
- iOS: simulador iPhone 18 Pro, iOS 27.3. Vision `VNRecognizeTextRequest`, nível `accurate`, idioma `pt-BR`, sem
  correção de idioma. Idiomas consultados no próprio SDK (`supportedRecognitionLanguages`): `pt-BR` disponível em
  `accurate` e `fast`, revisão 3. Sem download de modelo.
- Android: emulador `trydrive_api37` (arm64, API 37). ML Kit Text Recognition v2 **embutido**
  (`com.google.mlkit:text-recognition:16.0.1`, modelo latino no APK, cerca de 4 MB por arquitetura segundo a
  documentação). A versão não embutida (Play Services) baixa o modelo no primeiro uso, e leituras antes do download
  não devolvem resultado. Por isso foi descartada: a embutida funciona sem conexão desde a primeira leitura.

## Amostra

8 etiquetas de 1080×1440 px, desenhadas com a fonte do sistema, 3 leituras de cada uma
(`apps/mobile/integration_test/label_ocr_benchmark_test.dart`):

- limpa;
- girada 8°;
- girada 90°;
- pouca luz (fundo escuro, baixo contraste);
- desfocada (σ 2,5);
- ilegível (σ 14);
- destinatário com S/N, complemento e CEP incompleto;
- dois endereços sem marcação.

As etiquetas com destinatário trazem também remetente, nome, CPF e telefone fictícios, que não devem aparecer no
resultado.

## Resultado (acerto por campo do destinatário, depois do parser)

Campos medidos: logradouro, número/S/N, complemento, bairro, município, UF e CEP.

| Etiqueta | iOS: campos | iOS: tempo (ms) | Android: campos | Android: tempo (ms) |
|---|---|---|---|---|
| limpa | 7/7 | 1004 (1ª), 504, 474 | 7/7 | 619 (1ª), 109, 34 |
| girada 8° | 7/7 | 467–477 | 7/7 | 28–51 |
| girada 90° | 6/7 (bairro) | 450–455 | 7/7 | 25–30 |
| pouca luz | 7/7 | 466–478 | 6/7 (CEP) | 24–31 |
| desfocada | 7/7 | 450–462 | 7/7 | 23–27 |
| S/N + complemento + CEP incompleto | 7/7 (CEP vazio, com dúvida) | 432–446 | 7/7 | 17–18 |
| ilegível | ✅ "não deu para ler" | 161–164 | ✅ | 16 |
| dois endereços sem marcação | ✅ pede escolha | 429–433 | ✅ pede escolha | 14–23 |

As três leituras de cada etiqueta deram o mesmo resultado. A primeira leitura de cada sessão é mais lenta: o modelo é
carregado sob demanda.

### Câmera real (emulador Android, cena virtual)

| Medida | Valor |
|---|---|
| Abertura até a prévia, 1ª vez | ~6,0 s. Inclui a espera pela permissão, concedida por adb durante o teste: não representa o uso real |
| Abertura até a prévia, 2ª vez (permissão já concedida) | 74 ms |
| Leitura da foto da cena virtual | 148–157 ms. A cena não tem etiqueta, e o resultado foi "não deu para ler" |
| Foto no cache depois da leitura | nenhuma (apagada no `finally`; resíduos limpos ao abrir a tela) |

## Achados que viraram correção

1. **Foto girada 90° no iOS escolhia o remetente como destinatário (falso positivo silencioso).** O Vision lia cada
   linha certo, mas a ordenação "de cima para baixo" usava as coordenadas da foto sem girar, e a marcação
   "DESTINATÁRIO" caía antes do endereço do remetente. Duas correções:
   - Ordenação pela direção do próprio texto (ângulo mediano das linhas), no iOS e no Android.
   - Rede de segurança no parser: CEP ou cidade antes do logradouro num bloco derruba a marcação e obriga a escolher.
     Há teste unitário com a saída real que causou o erro.
2. **Câmera liberada com a prévia ainda na tela** (exceção do plugin no aparelho; o teste de widget não pegava). A
   prévia sai da árvore antes de liberar a câmera.
3. **Texto ampliado (2x)**: a tela da câmera estourava 49 px na leitura. Com texto grande, a tela rola e a prévia
   tem altura fixa.
4. **Permissões herdadas do plugin no Android** (microfone e armazenamento externo) removidas do manifesto final.
   Ficou só `CAMERA`, conferido com `aapt2 dump permissions`.

## Limites conhecidos

- Os campos que falharam (bairro no iOS a 90°, CEP no Android com pouca luz) ficam visíveis e editáveis antes de
  adicionar. Nada é enviado sem "Verificar endereços", e o servidor ainda geocodifica e confere.
- Heurística de etiqueta testada só com layouts sintéticos. Etiquetas reais de Mercado Livre, Shopee e Correios
  podem ter colunas, códigos de barras e abreviações não cobertos: falta amostra real autorizada.
- Não há "confiança numérica" exibida (a revisão pediu para não inventar). As dúvidas são qualitativas: número, CEP
  incompleto ou ausente, cidade/UF ausentes.

## Repetição após a revisão de código (2026-12-23)

Mesmas etiquetas, 3 leituras cada, com o parser e a ordenação nativa corrigidos:

| Etiqueta | iOS | Android |
|---|---|---|
| limpa, 8°, desfocada, S/N com CEP incompleto | 7/7 | 7/7 |
| girada 90° | **7/7** (antes 6/7) | 7/7 |
| pouca luz | 7/7 | 6/7 (CEP) |
| ilegível, dois endereços | correto | correto |
| tempo | 426–494 ms (837 ms na 1ª) | 16–57 ms (262 ms na 1ª) |

O bairro perdido no iOS a 90° vinha da tolerância entre linhas, medida pela caixa do texto: com a etiqueta girada, ela
virava o comprimento da linha. O benchmark não tinha pego os erros do parser porque as etiquetas eram bem formatadas;
os formatos que falhavam agora estão em `test/features/label_scan/label_regressions_test.dart`.

## Repetição na CTO REVIEW 012-R1 (2026-12-23)

Mesmas etiquetas, 3 leituras cada, com `ReadingOrder` extraído e a limpeza de dados pessoais no parser. OCR real em
simulador e emulador, não em aparelho físico:

| Etiqueta | iOS | Android |
|---|---|---|
| limpa, 8°, 90°, desfocada, S/N com CEP incompleto | 7/7 | 7/7 |
| pouca luz | 7/7 | 6/7 (CEP) |
| ilegível, dois endereços | correto | correto |
| tempo | 429–558 ms (1085 ms na 1ª); ilegível 156–163 ms | 14–89 ms (307 ms na 1ª) |

Os testes de lógica da ordenação (JVM e `RunnerTests`) são outra medição: não passam pelo OCR.

## Repetição e sequência na CTO REVIEW 013 (2026-12-23)

OCR real com as mesmas etiquetas, 3 leituras cada, em simulador iOS 27.3 e emulador Android 17:

| Etiqueta | iOS | Android |
|---|---|---|
| limpa, 8°, 90°, desfocada, S/N com CEP incompleto | 7/7 | 7/7 |
| pouca luz | 7/7 | 6/7 (CEP) |
| ilegível, dois endereços | correto | correto |
| tempo | 436–493 ms (843 ms na 1ª); ilegível 162–165 ms | 14–65 ms (220 ms na 1ª) |

Sequência de 5 leituras (`label_camera_test.dart`): câmera do emulador, texto sintético no lugar do OCR, uma execução.
Toque em "Ler" até o resultado: 469–1387 ms. Inclusão até a prévia seguinte: 44–227 ms. Falta o aparelho físico (US-1211).
