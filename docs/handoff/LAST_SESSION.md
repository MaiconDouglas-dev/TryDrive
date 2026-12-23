# HANDOFF — CHATGPT CTO · Correções da leitura de etiqueta (revisão de código do 3.2.2)

_Sessão de 2026-12-23 · Branch local `fix/leitura-etiqueta-3-2-2`, a partir da `main` em `2204da6` · **sem push**.
Handoff anterior: `SESSION_2026-12-18_CTO_REVIEW_012.md`. O ciclo 3.2.3 **não** foi iniciado._

O PO pediu uma revisão do código do 3.2.2 e autorizou corrigir todos os achados. Sem mudança no backend, na API ou nas
dependências.

## Achados e correções

| # | Achado | Correção |
|---|---|---|
| 1 | Destinatário não lido ("R FLORES" sem ponto) ⇒ remetente sugerido em silêncio | abreviação sem ponto reconhecida; destinatário marcado e não lido bloqueia a sugestão (`recipientMissing`) |
| 2 | "Rua 10, 250" ⇒ rua "Rua", nº 10 | número que faz parte do nome da via preservado |
| 3 | Número de 8 dígitos depois do CEP o substituía | vale o primeiro CEP; só formato mais confiável o troca; número no meio de texto não é CEP |
| 4 | "A/C Maria…" virava bairro e iria ao servidor | nomes e observações descartados; duas candidatas a bairro ⇒ vazio com aviso |
| 5 | Duas colunas misturavam os endereços | marcadores lado a lado ⇒ pede escolha e usa só a linha do logradouro |
| 6 | Diálogo de permissão reabria a câmera | `inactive` ignorado durante a abertura |
| 7 | Comparador intransitivo podia lançar exceção no Android | ordenação por fileiras; exceção vira falha de leitura |
| 8 | Formatos comuns mal lidos | uma linha só, rótulos juntos, "Cidade UF", CEP com ponto |
| 9 | "Adicionar" bloqueado sem explicação | estado por extenso convertido; mensagem "Falta completar o endereço" |
| 10 | iOS a 90° perdia o bairro | tolerância pela altura real da linha, em pixels |
| 11 | Foto esquecida até a próxima leitura | limpeza também ao iniciar o app |

## Evidências

| Verificação | Resultado |
|---|---|
| Regressões no código de `2204da6` | **39 falharam** |
| `flutter test --exclude-tags backend` depois | **344 aprovados** (eram 302) |
| `flutter analyze` / formatação | sem problemas |
| OCR real, iOS e Android | sem regressão; iOS a 90° de 6/7 para 7/7 (`LABEL_OCR_BENCHMARK.md`) |
| Câmera real, emulador Android | aprovado (permissão concedida por adb) |
| Builds debug Android e iOS (simulador) | ✓ / ✓ |

Backend e testes de contrato não foram executados: nada mudou nessa parte. O achado 7 não tem teste automatizado: a
exceção só foi reproduzida numa simulação da regra em Java (1 em 20 mil, com 80 linhas).

## Limites

- Um nome sozinho entre o logradouro e a cidade, sem "A/C", ainda pode ser lido como bairro.
- Colunas cujos títulos não ficam juntos na leitura não são detectadas.
- "Rua das Flores 123, 45" é lido como nº 45 (convenção da vírgula).
- Continuam sem validação: aparelho físico, recusa da permissão no diálogo real e etiquetas reais (US-1211).

## Commits

`15f0344` correções e testes · `docs: correções da leitura de etiqueta…` este handoff e a documentação.
