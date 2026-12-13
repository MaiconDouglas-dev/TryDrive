# ADR-0005 — OR-Tools + validador independente
**Status:** Aceita · 2026-12-12 (aprovada pelo PO)
**Contexto:** TSP/VRPTW de 1 veículo, até 200 paradas, restrições (janelas, travas, prioridade, concluídas).
**Alternativas:** heurística própria (NN + 2-opt); Timefold Solver; OR-Tools; serviço Vroom.
**Decisão:** Google OR-Tools Java 9.15.x (artefato `ortools-darwin-aarch64` disponível para dev no M5), routing library com `PATH_CHEAPEST_ARC` + `GUIDED_LOCAL_SEARCH`, limite de tempo configurável. Validador independente verifica cobertura, duplicatas, travas e janelas. Baseline: ordem original e vizinho mais próximo.
**Justificativa:** Maduro, suporta assimetria, janelas e penalidades; Apache-2.0.
**Consequências:** Dependência nativa (JNI) por plataforma — imagem Docker linux-x86-64/aarch64 correta. Resultado reportado como `FEASIBLE_APPROXIMATE` quando interrompido por tempo (GLS não prova otimalidade). Não usar 10.0.0-rc1.
