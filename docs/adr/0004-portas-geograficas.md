# ADR-0004 — Responsabilidades geográficas separadas em portas
**Status:** Aceita · 2026-12-12 (aprovada pelo PO)
**Contexto:** Fornecedores misturam geocoding, tiles, rotas e matriz em uma "API de mapas"; isso causa lock-in e custo opaco.
**Decisão:** `GeocodingPort`, `RoutingPort`, `DistanceMatrixPort`, `RouteOptimizerPort` no backend; renderização de mapa e navegação (deep link) no mobile. Cada porta tem adapters intercambiáveis por configuração e métricas de custo/uso.
**Consequências:** Pequeno custo de abstração, justificado por troca real esperada de fornecedores.
