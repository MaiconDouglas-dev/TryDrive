# ADR-0006 — Flutter + Riverpod + Drift (offline-first)
**Status:** Aceita · 2026-12-12 (aprovada pelo PO)
**Contexto:** Android primeiro, iOS depois; execução precisa funcionar sem rede.
**Alternativas de estado:** Riverpod, Bloc, Provider. **Banco local:** Drift (SQLite), Isar, Hive.
**Decisão:** Flutter estável (3.50.3 em 2026-12-10), Riverpod, Dio, Drift, flutter_secure_storage, MapLibre. Versões e APIs serão verificadas via Context7 no scaffold (Fase 3).
**Justificativa:** Drift dá SQL relacional + migrações (rota/paradas/encomendas são relacionais); Riverpod é testável sem BuildContext.
**Consequências:** Fila de sync própria com Idempotency-Key; dados locais criptografados avaliados (SQLCipher) por conter PII.
