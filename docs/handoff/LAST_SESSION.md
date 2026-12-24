# HANDOFF — CHATGPT CTO · US-1218, implementação da ADR-0011

_Sessão de 2026-12-24 · branch local `feat/us-1218-confirmacao-versionada`, sobre `bf6ee28` · **sem push, PR nem merge**.
Autorização do PO: contrato, migração aditiva, versão e chave obrigatórias, recuperação transacional e app._

## 1. Servidor

- **Confirmação** (`POST /routes/{id}/imports/{batchId}/commit`): exige `version` e `Idempotency-Key`. Ordem das recusas:
  400, chave com outra intenção, lote já usado, versão divergente, lote não pronto. Chave, versão e política são gravadas
  no lote, na transação das entregas.
- **Recuperação** (`POST /imports/{id}/commit-recovery`): trava só a linha do lote, por id e conta. Se está numa rota,
  devolve a rota e a atribuição. Se está aberto em V, um `UPDATE` condicional avança a versão. A resposta só é montada
  depois do `COMMIT`.
- **503 próprio:** só o `55P03` desta trava vira `COMMIT_STATUS_UNKNOWN`, tratado no controlador da importação, depois do
  rollback. O tratamento global não mudou.
- **V19:** três colunas anuláveis em `import_batch`, todas ou nenhuma. Aplicada também no banco local, que tinha 39 lotes
  confirmados antes dela.

## 2. App

- A tentativa (chave, lote, rota e versão) nasce no toque, com a versão que estava na tela.
- Resultado incerto: chama a recuperação uma vez; depois, só por "Conferir de novo", com os mesmos dados. A confirmação
  nunca é reenviada sozinha.
- Só `NOT_APPLIED` do mesmo lote e da tentativa ativa libera, e ainda pede nova conferência. O `GET` do lote não é mais
  usado para liberar.
- `COMMITTED` próprio conclui; de outro aparelho ou desconhecido mostra a rota real, sem anunciar sucesso.
- `VERSION_CONFLICT` ao confirmar mostra a lista do servidor e pede nova conferência, sem trocar a versão em silêncio.

## 3. Os dois defeitos da investigação, invertidos

| Cenário | Antes | Agora |
|---|---|---|
| Confirmação de V depois da edição de outro aparelho | 200, entraram 3 paradas no lugar de 2 | 409 `VERSION_CONFLICT`, nada gravado |
| Confirmação que chega depois da recuperação | 200, 4 encomendas | 409 `VERSION_CONFLICT`, nada gravado |

**Controle negativo:** sem a comparação de versão, 4 testes falham.

## Validação (execução local)

| Verificação | Resultado |
|---|---|
| `./mvnw verify` | 287 unitários e 225 de integração aprovados (eram 210); 4 pulados (`OsrmContractIT`) |
| App, `flutter analyze` e testes | sem avisos; 528 aprovados (eram 517) e 6 goldens |
| Contrato contra o servidor local | 12 aprovados (eram 11). O novo usa o controlador do app e o servidor reais: resposta perdida, pedido atrasado e outro aparelho |
| Builds de depuração | Android e simulador iOS |
| Logs do servidor durante o contrato | sem endereço nem chave de tentativa |

Um teste antigo da leitura de etiquetas ("sair durante o OCR e revisar") falhou uma vez, com a suíte do servidor rodando ao
mesmo tempo. Ele verifica se a foto já foi apagada do disco. Passou em 3 repetições isoladas e na suíte completa. A leitura
de etiquetas não mudou nesta entrega; a causa provável é tempo de disco, não confirmada.

## Limites

- **Fechar o app ou perder a sessão durante a dúvida apaga a tentativa e o bloqueio (US-1220). O piloto não está liberado.**
- Dois lotes independentes ainda podem conter as mesmas entregas; os testes "SEGUE POSSÍVEL" mantêm isso visível.
- A recuperação encerra todas as tentativas de V, inclusive a de outro aparelho.
- `version=abc` recebe 400 `INVALID_PARAMETER`, código que a API já usava para tipo errado, e não `VALIDATION_FAILED`.
- Não testados: queda real do processo ou do banco, latência e pool sob carga. O CI não rodou nesta branch.
- Servidor e app precisam sair juntos: um app anterior recebe 400 ao confirmar.

## Decisões necessárias

- **CTO:** revisar a implementação e aceitar, ou não, o `INVALID_PARAMETER`.
- **PO:** push, PR e merge; autorizar a US-1220.

## Próxima ação

Revisão do CTO. A 014-B e a 3.3 não foram iniciadas.
