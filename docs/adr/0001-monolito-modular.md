# ADR-0001 — Monólito modular
**Status:** Aceita · 2026-12-12 (aprovada pelo PO)
**Contexto:** Desenvolvedor individual, MVP, baixo custo, domínio ainda em descoberta.
**Alternativas:** microsserviços; monólito sem fronteiras; monólito modular.
**Decisão:** Um único artefato Spring Boot, módulos por feature com fronteiras verificadas em teste (Spring Modulith ou ArchUnit).
**Justificativa:** Deploy simples, transações locais, refatoração barata; fronteiras explícitas permitem extrair o módulo de otimização como worker se a CPU exigir.
**Consequências:** Disciplina de dependências testada no CI; sem chamadas de rede entre módulos.
