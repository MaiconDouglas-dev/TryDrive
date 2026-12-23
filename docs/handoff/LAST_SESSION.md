# HANDOFF — CHATGPT CTO · CTO REVIEW 013 e ENV-001

_Sessão de 2026-12-23 · branch local `feat/leitura-continua`, criada sobre `docs/env-001-contexto` (base `main` em
`d4b62d7`) · **sem push nem merge**. Handoff anterior: `SESSION_2026-12-23_CTO_REVIEW_012_R1.md`. O 3.2.4 **não** foi
iniciado. Backend, API, contrato e dependências não mudaram._

## 013-A — nome no complemento rotulado

A hipótese se confirmou: `Complemento: apto 8 Maria Sintetica` ia inteiro para o endereço.

| | Antes (`d4b62d7`) | Depois |
|---|---|---|
| Parser, 13 casos | 8 falham | todos passam |
| Tela, corpo do `POST /imports` e Editar | 2 de 2 falham | todos passam |

- O valor rotulado passa por `addComplement`. "apto 8" fica; a sobra vira pergunta e bloqueia a inclusão.
- A sobra de um complemento rotulado nunca vira bairro sozinha, mesmo que comece com "Santa" ou "Vila".
- "Compl." com ou sem dois-pontos é reconhecido. "apto 8 bloco B", "Edifício Horizonte", "casa fundos" e ruas numeradas
  não mudam. Sem lista de nomes.

## 013-B — leitura contínua

- **Fluxo:** "Adicionar e ler próxima" aceita uma encomenda e abre a câmera; a foto exige toque em "Ler". A tela mostra
  total, última inclusão, "Desfazer" e "Revisar lista".
- **Sessão (`ScanSession`):** só em memória, separada do rascunho, integrada uma vez. Desfazer e descartar não tocam nas
  linhas anteriores. Sair oferece continuar, revisar ou descartar, e avisa se a etiqueta na tela fica de fora.
- **Repetição:** mesmo logradouro, número e complemento pedem "É outra encomenda".
- **Limites do total combinado:** 500 linhas, 50.000 caracteres com quebras, 300 por linha e o `route.max_stops` da conta.
- **Pendências:** com correção pendente, pedido em curso ou resultado incerto, a câmera não abre e o rascunho recusa a
  inclusão. Novo no estado: `commitUncertain`, a confirmação sem resposta e sem conferência.

**Mudança na leitura única:** "Editar" agora devolve o endereço à tela da leitura ("Usar este endereço"), e não direto à
conferência. É um toque a mais, em troca de poder continuar a sequência.

## Critérios de aceite

| Critério | Evidência (câmera, OCR e servidor simulados) |
|---|---|
| 1. 2 + 3 − 1 = 4 em ordem; descartar preserva 2 | sessão e tela |
| 2. Repetidas e toque duplo; falha na 7ª; limites exatos e com excesso | sessão e tela |
| 3. Pausa na foto, volta rápida, saída, troca de conta | tela; troca durante OCR, edição e pergunta de saída |
| 4. Sem rede e verificação posterior; 10, 20 e 50 etiquetas | um `POST` no sucesso; no máximo 1 câmera e 1 OCR ao mesmo tempo |
| 5. 320 e 430 pt, texto a 200%, alvos de 48, rótulos, movimento reduzido | tela; leitor de tela real **não** testado |

Bugs do código novo achados pelos testes e corrigidos: "Desfazer" e "Revisar" presos após incluir; corte de 38 px em 320 pt.

## Execuções locais

| Verificação | Resultado |
|---|---|
| Suíte equivalente ao CI | **431 aprovados** (eram 384) |
| Imagens de referência | 6 aprovadas |
| Formatação, `flutter analyze` | sem problemas |
| Build debug Android e iOS (simulador) | ✓ / ✓ |
| Nativos: JVM / `RunnerTests` | 2 aprovados / 3 aprovados |
| OCR real, emulador Android | 7/7 campos; pouca luz 6/7 (CEP), como antes; 14–65 ms (1ª: 220 ms) |
| OCR real, simulador iOS | 7/7 em todas; 436–493 ms (1ª: 843 ms) |
| **Contrato contra o backend local** | **não executado:** a VM do Docker Desktop parou de responder |

**Tempos com a câmera do emulador Android 17** (cena virtual), uma execução, 5 leituras com texto sintético no lugar do OCR:

| Medida | ms |
|---|---|
| Primeira abertura (inclui a concessão da permissão) | 6842 |
| Toque em "Ler" → resultado | 1182, 1387, 473, 469, 510 |
| Inclusão → prévia seguinte | 196, 227, 55, 44, 50 |

Amostra pequena e emulador: não representa um aparelho físico.

## ENV-001

- `CLAUDE.md` não guarda mais progresso; a exigência do `ApiSecuritySweepIT` ficou num só lugar, com inventário, BOLA,
  exportação e exclusão. `PROJECT_CONTEXT.md` virou estado, decisões, bloqueios e próxima ação. `MCP_SETUP.md` separa
  projeto, registro histórico e máquina, sem o passo de criar o remoto.
- Linhas/palavras (`wc -lw`): `CLAUDE.md` 124/1459 → 126/1444 · `PROJECT_CONTEXT.md` 108/1347 → 67/589 ·
  `LAST_SESSION.md` 84/845 sem mudança na ENV-001. Total 316/3651 → 277/2878. Não indica economia de cota.
- Não verificados: Playwright, autenticação do GitHub MCP, plugins, hooks e consumo do plano.

## Pendências e limites

- **US-1211 aberta:** aparelho físico, etiquetas autorizadas, pouca luz, giro, duas colunas, modo avião, recusa da
  permissão e interrupção real.
- **Contrato:** repetir os 10 testes com o Docker de volta, antes do merge.
- **Plano:** o app conta logradouro + número distintos. Sem rede, ou se a rota já tiver paradas, só o servidor bloqueia,
  na confirmação. Grafias diferentes do mesmo lugar podem contar duas vezes.
- **Sessão em memória:** se o sistema encerrar o app, as leituras ainda não revisadas se perdem, como o rascunho.
- "Bairro: Pinheiros Fulano", com rótulo e nome na mesma linha, ainda entra como bairro. A conferência mostra.

## Decisões necessárias

- **CTO:** revisar 013 e ENV-001; aceitar ou não o "Editar" que volta à leitura.
- **PO:** push e merge; aparelho e etiquetas; aceite da ADR-0010.

## Commits

`d7f48ae` ENV-001 · `39a5fea` 013-A · `f761b3c` 013-B · `6adbc2e` formatação · documentação em seguida.
