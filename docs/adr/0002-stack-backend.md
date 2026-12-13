# ADR-0002 — Java 21 LTS + Spring Boot 4.x + Maven Wrapper
**Status:** Aceita · 2026-12-12 (aprovada pelo PO)
**Contexto:** Java 21 Temurin já instalado. Spring Boot 4.2.0 é a última estável no Maven Central (consulta 2026-12-12). Maven não está instalado globalmente.
**Alternativas:** Java 25 LTS (mais novo; exigiria instalar JDK); Spring Boot 3.5 (suporte OSS encerrado em jun/2026 segundo fontes públicas — verificar); Gradle.
**Decisão:** Java 21 LTS, Spring Boot 4.x (versão exata fixada no scaffold após verificar compatibilidade de springdoc-openapi, Spring Modulith, Hibernate Spatial e Testcontainers via Context7), Maven Wrapper.
**Justificativa:** Pedido do PO; LTS instalado; Maven Wrapper evita dependência global.
**Consequências:** Reavaliar Java 25 quando o ecossistema estiver estável no projeto. Hibernate Spatial/PostGIS via BOM.
