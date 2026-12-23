# HANDOFF — CHATGPT CTO · CTO REVIEW 012-R1 (pendências)

_Sessão de 2026-12-23 · Branch `fix/pendencias-012-r1`, a partir da `main` em `261386e` · **na `main` em `895592a`**, com o
`mobile-ci` verde (382 testes); o relatório abaixo foi escrito antes do merge. Handoff
anterior: `SESSION_2026-12-23_LEITURA_ETIQUETA_R1.md`. O ciclo 3.2.3 **não** foi iniciado._

Backend, API e contrato não mudaram. Única dependência nova: JUnit 4.13.2, só nos testes do Android.

## Item 1 — dados pessoais no endereço

- **Antes:** CPF, telefone, e-mail e observação na linha da rua viravam complemento. Um nome solto virava bairro.
- **Agora:** documento, telefone, e-mail, "A/C", rótulos de pessoa e observações saem de qualquer ponto da linha, com ou
  sem vírgula, antes da interpretação. O complemento de formato conhecido ("apto 8", "bloco B", "Edifício X") fica.
- **Nome ou bairro?** Só entra sozinho o bairro com rótulo ou palavra de bairro no começo (Jardim, Vila, Centro,
  Santa…). O resto ("Pinheiros", "Maria Sintetica") aparece como pergunta: Bairro, Complemento ou Não usar. "Adicionar à
  lista" só libera depois da resposta.
- `POST /imports` interceptado: o corpo tem só os campos do endereço. A verificação explícita continua.

## Item 2 — a mesma linha em dois aparelhos

- **Antes:** qualquer mudança na linha era tomada como prova. A tentava 30, B gravava 31, e o app mostrava 30.
- **Agora:** o app compara o conteúdo (campos do servidor x correção pretendida). Sem prova, a correção fica guardada, o
  rascunho e a prévia mostram o que o servidor tem, e a tela exibe os dois valores com "Usar minha correção" e "Manter a
  do servidor". "Conferi as linhas" não aparece nem libera enquanto houver correção pendente. Nada é reenviado sozinho.
- Também cobertos: linha tirada em outro aparelho, mudança em outra linha, falha na consulta, novo conflito ao
  reaplicar, troca de conta e mudança percebida na consulta automática.
- **Limite:** a comparação é conservadora. Se o servidor gravou a correção, mas a leu de forma diferente do texto, o app
  pergunta em vez de supor.

## Item 3 — câmera e ordenação

- Sair do app, da tela ou da conta com a foto sem resposta cancela a leitura; a foto atrasada só é apagada. Antes, ela
  podia fechar a câmera nova. No reconhecimento a câmera já está livre, e o resultado aparece na volta.
- A liberação não depende mais de um quadro desenhado; a próxima câmera só abre depois da anterior liberada.
- Fileiras mantidas nas duas plataformas, em função pura (`ReadingOrder`). Centros (30,0), (20,4), (10,8), tolerância 5:
  mesma ordem nas 6 permutações. No iOS, coberto também o eixo y do Vision, que cresce para cima.

## Evidências

Reprodução antes de corrigir, no código de `261386e`:

| Item | Falhas antes | Depois |
|---|---|---|
| 1 — parser | 18 de 22 casos novos, incluindo os três do CTO | todos passam |
| 2 — dois aparelhos | 10 de 10 (*) | todos passam |
| 3 — câmera | 8 de 9 | todos passam |

(*) O caso da consulta automática foi refeito depois, porque o primeiro cenário não exercitava a consulta. A versão
final foi confirmada reativando o comportamento antigo: falha sem a correção e passa com ela.

Execuções **locais** (feitas antes do merge; depois dele o `mobile-ci` passou com os mesmos 382 testes):

| Verificação | Resultado |
|---|---|
| Suíte equivalente ao CI (`--exclude-tags backend,golden`) | **382 aprovados** (base no CI: 338) |
| Suíte local com imagens de referência | **388 aprovados** (eram 344) |
| Contrato contra o backend local real | **10 aprovados**, um novo com dois aparelhos |
| Formatação, `flutter analyze` | sem problemas |
| Builds debug Android e iOS (simulador) | ✓ / ✓ |

Ordenação e leitura, medidas em separado:

| Tipo | Onde | Resultado |
|---|---|---|
| Lógica | JVM (`./gradlew :app:testDebugUnitTest`) | 2 aprovados |
| Lógica | simulador iOS (`RunnerTests`) | 3 aprovados |
| OCR real | simulador iOS | 7/7 campos em todas as etiquetas; 429–558 ms (1ª: 1085 ms) |
| OCR real | emulador Android | 7/7, exceto pouca luz 6/7 (CEP), como antes; 14–89 ms (1ª: 307 ms) |
| Câmera real | emulador Android, permissão por adb | aprovado; reabertura em 41 ms |

Os testes nativos de lógica não rodam no CI.

## Pendências

- **US-1211:** sem aparelho físico nesta sessão. Continuam sem validação: etiqueta impressa, modo avião, recusa da
  permissão no diálogo real, giro de 90°, pouca luz e duas colunas com câmera de verdade, e a saída do app durante a foto
  com o plugin real (aqui, só com câmera simulada).
- Um nome que comece com palavra de bairro ("Santa…", "Vila…") ainda pode ser lido como bairro. A conferência mostra.
- Bairro comum sem palavra conhecida exige um toque a mais. É o preço da regra pedida; vale medir em campo.
- "Rua das Flores 123, 45" continua lido como nº 45.

## Commits

`47385a1` item 1 · `554d556` item 2 · `08c5be1` câmera · `a539ff8` ordenação · teste de contrato e documentação em seguida.
