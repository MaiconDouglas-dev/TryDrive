# Histórico de alterações

Tudo o que já mudou no projeto, desde o primeiro commit. O [README](../../README.md) traz só o essencial; o registro
completo fica aqui.

## Por mês

| Mês | O que aconteceu |
|---|---|
| [Dezembro de 2026](2026-12.md) | Fundação, backend completo (Fase 1), motor de rotas (Fase 2) e app até a leitura de etiqueta (3.2.2) |

## Regra

Toda alteração que vai para a `main` ganha **uma linha** no arquivo do mês, **no mesmo commit ou branch** da mudança.
Sem essa linha, a mudança não está pronta para merge.

1. Abra o arquivo do mês (`AAAA-MM.md`). Mês novo: crie o arquivo e acrescente a linha na tabela acima.
2. Coloque a linha no topo da seção do dia. Dia novo: crie a seção `## DD/MM/AAAA` acima das outras.
3. Preencha três colunas:

| Coluna | O que escrever |
|---|---|
| **Ciclo** | Ciclo ou revisão (`3.2.2`, `012-R1`), ou `Processo` para mudanças na forma de trabalhar |
| **O que mudou** | O efeito, em linguagem simples, sem jargão |
| **Commits** | Hash curto. O commit que contém a própria linha ainda não tem hash: use o título e troque pelo hash na alteração seguinte |

## Onde está cada tipo de registro

| Quero saber… | Onde |
|---|---|
| O que mudou, em linguagem simples | Esta pasta |
| Detalhe técnico por versão | [CHANGELOG](../../CHANGELOG.md) |
| Como cada ciclo foi feito e testado | [Handoffs](../handoff/) |
| Por que uma decisão foi tomada | [ADRs](../adr/README.md) |
| O que vem a seguir | [Roadmap](../ROADMAP.md) e [Backlog](../BACKLOG.md) |
