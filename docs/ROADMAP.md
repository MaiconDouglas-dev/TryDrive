# Roadmap

_Atualizado 2026-12-17 · Não avançar de fase sem aprovação do PO. Estimativas omitidas até a Fase 1 calibrar velocidade._

| Fase | Objetivo | Entregáveis | Depende de | Critério de saída |
|---|---|---|---|---|
| **0 Discovery** ✅ | Fundação | Docs, ADRs propostas, custos, MCPs | — | Aprovação do PO/CTO |
| **1 Core Backend** ✅ (aguardando aprovação; ver handoff/PHASE1_REVIEW.md) | API básica segura | Scaffold Spring Boot + Compose (PostGIS) + Flyway + CI; identity, users, vehicles, addresses (parser BR + dedupe), deliveries (estados), routes (versões manuais), subscriptions (entitlements); testes BOLA; PostgreSQL MCP read-only | ADRs 0001/0002/0007/0008 aceitas; Docker ativo | Fluxo "importar colagem → paradas → ordem manual" via API, testes verdes no CI |
| **2 Routing Engine** ✅ (aprovada pelo CTO, REVIEW 007) | Otimização confiável | OSRM regional em Compose; portas + adapter OSRM; geocoding (benchmark de 2–3 provedores com dados sintéticos); OR-Tools + validador + baseline; reotimização; benchmarks 10/20/50/100/200 | Fase 1; ADRs 0003/0004/0005 | Relatório de benchmark reproduzível; nenhuma rota inválida marcada ótima |
| **3 Mobile MVP** 🟡 (3.1.1 ✅, 3.1.2 ✅, 3.1.3 ✅, 3.1.4 ✅, 3.2.1 ✅, correções R1 ✅, 3.2.2 a 3.2.4 em revisão) | App utilizável | Flutter, design system, auth (e-mail, Apple, Google), home, inserção manual, câmera + OCR local, leitura contínua de etiquetas, revisão de paradas, mapa, execução offline, navegação externa, reotimização | Fases 1–2; ADR-0006 | Rota completa executada offline em emulador e aparelho real |
| **4 Beta** | Campo | 5–20 entregadores, métricas, correções, financeiro básico, auditoria do APK com REA, revisão LGPD | Fase 3; parecer jurídico | Métricas de sucesso coletadas; crash-free > meta |
| **5 Monetização** | Receita | Pagamentos (lojas/Stripe/Mercado Pago a avaliar), planos ativos, publicação, observabilidade, suporte, landing page | Fase 4 | Primeiros assinantes pagantes |
| **6 Inteligência** | Diferenciais | Address Intelligence, Predictive (regras + estatística), Smart Parking, Package Intelligence, Financial Intelligence, Copiloto IA | Dados reais | Ganho mensurável vs. baseline |
| **7 Expansão** | B2B | Multi-veículo, equipes, painel web, integrações oficiais, API comercial | Tração | — |

## Detalhamento Fase 1 (proposta de ordem)
1. Scaffold backend + Maven Wrapper + Compose Postgres/PostGIS + Flyway V1 + CI GitHub Actions.
2. Identity (registro, login, refresh rotativo, logout, reset) + rate limit + testes de segurança.
3. Users/profile + vehicles (custo/km).
4. Addresses: parser de colagem/CSV BR, normalização, dedupe, issues.
5. Routes/stops/parcels + máquina de estados + versões manuais.
6. Entitlements + verificação de `route.max_stops`.
7. Testes cross-tenant automatizados para todos os endpoints.

## Detalhamento Fase 2 (aprovada pelo PO em 2026-12-13)
| Ciclo | Entrega | Backlog | Status |
|---|---|---|---|
| 2.1 | Portas `DistanceMatrixPort`, adapter OSRM `/table` (testado contra servidor falso), problema de otimização, **validador independente**, baselines ordem original e vizinho mais próximo | US-601 (parcial), US-603 | ✅ |
| 2.2 | Correções da CTO REVIEW 002 (R2-1…8); OSRM real em Docker com extrato regional, health check, medições de RAM/disco/tempo; adapter `/route`; contrato com o motor real (10–200 paradas) | US-601, EPIC-R2 | ✅ (SP + Campinas; Sudeste aguarda mais RAM no Docker) |
| 2.3 | OR-Tools (time limit, GLS), obrigatório × preferência, preparação da reotimização, benchmarks 10/20/50/100/200 sintético + OSRM real, workflow opcional, pesquisa de geocodificação | US-602, US-605, US-604 (prep.) | ✅ (corrigido na CTO REVIEW 004, 2026-12-15) |
| 2.4 | Geocodificação: viabilidade do CNEFE (feita), base própria em PostGIS, `GeocodingPort`, benchmark com referência independente, inteligência geográfica | US-606, US-701 (prep.) | ✅ São Paulo + Campinas (aguarda revisão; provedores externos e API pendentes) |
| 2.5 | 2.5.1 geocodificador · 2.5.2 importação · 2.5.3 memória/agrupamentos · 2.5.4 API assíncrona · 2.5.5 reotimização/versões · 2.5.6 ponta a ponta + OpenAPI + plano mobile | US-604, US-606, US-607, US-608, US-701 | ✅ (2026-12-15; na `main` em 2026-12-16) |
| 2.5.7 | Final Backend Hardening (CTO REVIEW 006): revisão da rota cobre o plano, geocodificação com `FAILED` + nova tentativa + fencing, chave da memória sem colisões, fila com fencing por tentativa, cancelamento real do OR-Tools, teto global sob concorrência, 4xx para entradas inválidas, contratos e OpenAPI | EPIC-R6 | ✅ (2026-12-16; na `main` `3c7c2b1`; aprovado na CTO REVIEW 007) |
| 3.1.1 | Mobile Foundation (CTO REVIEW 007): OpenAPI fiel (usuário fora dos parâmetros, 201/202/204, Bearer, Problem, opcionais anuláveis), replay idempotente com aprovações, fundação Flutter (config, Dio, sessão com refresh único, erros, log seguro, pt-BR), cliente Dart gerado, CI mobile | EPIC-11 | ✅ Android (emulador) e iOS (simulador) (2026-12-17; na `main`) |
| 3.1.2 | Design system, splash, estados de sessão e navegação | EPIC-11 | ✅ (na `main`, `e5e4f25`) |
| 3.1.3 | Autenticação: e-mail/senha, recuperação de senha, Google e Apple validados no servidor | EPIC-11 | ✅ revisado pelo CTO (REVIEW 010; na `main`, `81a8b8e`); login social e e-mail real aguardam credenciais do PO |
| 3.1.4 | Ajustes, tema claro por padrão, preferências, sessões revogáveis, métodos de acesso, exportação e exclusão de conta (ADR-0010) | EPIC-11 | ✅ revisado pelo CTO (REVIEW 011; na `main`, `ee80024`) |
| 3.2.1 | Home do dia e entrada de endereços (digitar e colar) integradas à importação e às rotas | EPIC-12 | ✅ na `main` com as correções R1 (`c570f28`); casos de borda da CTO REVIEW 012 em revisão |


## Detalhamento Fase 3 (reorganizado pelo PO em 2026-12-17, CTO REVIEW 008)
OCR saiu da Fase 4 e entrou na Fase 3. Login com Google e com Apple entram no MVP. Fases 4–7 preservadas.

| Ciclo | Entrega | Status |
|---|---|---|
| 3.1.1 | Fundação Flutter (config, rede, sessão, erros, log seguro, pt-BR, cliente gerado, CI) | ✅ |
| 3.1.2 | Design system, splash, estados de sessão e navegação; correções de sessão (logout/troca de conta) | ✅ |
| 3.1.3 | Autenticação: cadastro, login, recuperação; Sign in with Apple e Google | ✅ (login social aguarda credenciais) |
| 3.1.4 | Configurações, segurança, privacidade e resposta dos botões ([interações por ciclo](architecture/DESIGN_SYSTEM.md#quando-usar-movimento)) | ✅ |
| 3.2.1 | Home e inserção manual de endereços | ✅ na `main`, com as correções 011-R1 e 012 |
| 3.2.2 | Câmera e reconhecimento OCR (no aparelho), uma etiqueta por vez | 🟡 em revisão (CTO REVIEW 012 e 012-R1); falta aparelho físico (US-1211) |
| 3.2.3 | Leitura contínua de etiquetas | 🟡 na `main` (`9ef0e88`); correções da CTO REVIEW 013-R1 também (`90cf672`); falta aparelho físico (US-1211) |
| 3.2.4 | Revisão e organização das paradas | 🟡 014-A (busca, local e grupos) na `main` (`549933e`); correções 014-A-R1 também (`c811b04`); US-1218 (ADR-0011) na `main` (`e39b280`); US-1220 (tentativa guardada no aparelho) na `main` (`62f8665`), com as correções da revisão (`f0c7bb8`); 014-B.1 (ajuste manual, sem mapa real) aprovada tecnicamente pelo CTO em 26/12/2026 (`9df9ba3`), na `main` pelo PR #4 (`a2814c7`); 014-B.2 (mapa real com MapLibre e Stadia) implementada na branch `feat/014-b2-mapa-real` (`0f159a6`), com as correções da revisão R1 (`734b77e`: chave só ao provedor, troca segura do pino) aprovadas tecnicamente pelo CTO em 26/12/2026 para a validação física interna, sem push; falta validar com chave real em celular físico |
| 3.2.5 | Rota do dia e aviso ao cliente pelo WhatsApp (pedido do PO, 28/12/2026) | 🟡 em revisão na `feat/rota-do-dia-whatsapp`; ADR-0013 proposta |
| 3.3 | Mapas e otimização | ⏳ |
| 3.4 | Execução, navegação externa e offline | ⏳ |
| 3.5 | Reotimização | ⏳ |
| 3.6 | Performance e acessibilidade | ⏳ |
| 3.7 | Auditoria de segurança e privacidade | ⏳ |
