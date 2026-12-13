# ADR-0003 — Roteamento self-hosted (OSRM) para matriz e rotas
**Status:** Aceita · 2026-12-12 (aprovada pelo PO)
**Contexto:** Matriz cresce (n+1)². 100 paradas = 10.201 elementos; a US$ 5/1000 (Google Route Matrix Essentials) seria ~US$ 51 por otimização (ver COST_MODEL). Incompatível com assinatura de ~R$ 20–35/mês.
**Alternativas:** Google Routes; Mapbox/Geoapify Matrix (pagos por elemento); OSRM; Valhalla; GraphHopper (self-hosted).
**Decisão:** OSRM (BSD-2, v26.11.0) com perfil `car` sobre extrato OSM, atrás de `DistanceMatrixPort`/`RoutingPort`. Benchmark comparativo com Valhalla e GraphHopper na Fase 2 antes de aceitar definitivamente.
**Justificativa:** Custo fixo de infraestrutura, `/table` rápido e assimétrico, sem limite de uso.
**Consequências:** Precisamos operar a atualização periódica dos dados OSM e atribuição ODbL. Sem trânsito em tempo real (duração é "free-flow" — rotular). Perfil moto não diferenciado. Dev local com extrato regional (RAM de 16 GB).
