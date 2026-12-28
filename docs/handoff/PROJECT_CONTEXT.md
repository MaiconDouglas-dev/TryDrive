# Contexto do Projeto (para novas sessões de IA)

_Atualizado: 2026-12-28. Só estado atual, decisões ativas, bloqueios e próxima ação. O que já passou está em
`docs/history/`, `docs/handoff/PHASE1_REVIEW.md`, `PHASE2_REVIEW.md` e nos `SESSION_*.md`._

**O quê:** SaaS "Delivery Intelligence" (nome provisório), copiloto logístico para entregadores autônomos brasileiros
(Mercado Livre, Shopee, Amazon, transportadoras). Importa endereços, agrupa encomendas em paradas, ordena e otimiza,
executa com estados auditáveis e lembra endereços difíceis. Offline e lucro real estão planejados.

**Quem:** Maicon (PO, decide) · ChatGPT (CTO, revisa) · Claude (engenheiro, implementa).

**Onde:** `~/Developer/delivery-intelligence` · GitHub privado `MaiconDouglas-dev/TryDrive` · CI `backend-ci` e
`mobile-ci`. Fluxo: branch local → autorização do PO → merge fast-forward na `main` → CI → branch apagada.

## Estado atual

| Fase ou ciclo | Situação | Detalhe |
|---|---|---|
| Fase 1, backend | concluída | `PHASE1_REVIEW.md` |
| Fase 2, motor de rotas | concluída, aprovada pelo CTO (REVIEW 007) | `PHASE2_REVIEW.md` |
| 3.1.1 a 3.1.4, fundação, design, autenticação, ajustes | na `main`, revisados pelo CTO (3.1.4 na REVIEW 011) | `SESSION_2026-12-17_FASE3_*.md` |
| 3.2.1, início e entrada de endereços | implementado, na `main`, com as correções 011-R1 e 012 | `SESSION_2026-12-18_*.md` |
| 3.2.2, leitura de uma etiqueta | na `main` com as correções 012-R1; **falta validar em aparelho físico (US-1211)** | `SESSION_2026-12-23_CTO_REVIEW_012_R1.md`, `docs/research/LABEL_OCR_BENCHMARK.md` |
| 3.2.3, leitura contínua (CTO REVIEW 013) | na `main` (`9ef0e88`); **falta aparelho físico (US-1211)** | `SESSION_2026-12-23_CTO_REVIEW_013.md` |
| Correções 013-R1 (confirmação e paradas) | na `main` (`90cf672`) | `SESSION_2026-12-24_CTO_REVIEW_013_R1.md` |
| 3.2.4, primeira parte (CTO REVIEW 014-A): busca, local e grupos | na `main` (`549933e`); o pino é a 014-B | `SESSION_2026-12-24_CTO_REVIEW_014_A.md` |
| Correções 014-A-R1 (decisão em dúvida e aviso de local) | na `main` (`c811b04`), aprovadas tecnicamente pelo CTO | `SESSION_2026-12-24_CTO_REVIEW_014_A_R1.md` |
| US-1218, investigação e provas (R1) | na `main` pelo PR #3 (`bf6ee28`), aprovadas tecnicamente pelo CTO | `SESSION_2026-12-24_CTO_REVIEW_US_1218_R1.md` |
| US-1218, correção (ADR-0011): servidor e app | na `main` (`e39b280`), com envio único da confirmação; protocolo do servidor e envio único aceitos pelo CTO | `SESSION_2026-12-26_US_1218_ENVIO_UNICO.md`, `SESSION_2026-12-24_US_1218_ADR_0011.md` |
| US-1220, confirmação sobrevive ao fechamento do app | na `main` (`17dc7a7`, `62f8665`) | `SESSION_2026-12-26_US_1220.md` |
| US-1218/US-1220, revisão do CTO: resposta incoerente e registro ilegível | na `main` (`94e23e5`, `f0c7bb8`); **aprovadas para o alpha interno** (CTO REVIEW 014-B.1), não para entregas reais | `SESSION_2026-12-26_US_1220_R1.md` |
| 3.2.4, 014-B.1: ajuste manual do ponto na conferência, sem mapa real | na `main` pelo PR #4 (`9df9ba3`, `a2814c7`); aprovada tecnicamente pelo CTO em 26/12/2026 | `SESSION_2026-12-26_CTO_REVIEW_014_B_1.md` |
| 3.2.4, 014-B.2: mapa real no ajuste (MapLibre + Stadia) | `0f159a6`, na branch `feat/014-b2-mapa-real`, **só local**; falta validar com chave real em celular físico | `SESSION_2026-12-26_CTO_REVIEW_014_B_2.md` |
| 3.2.4, 014-B.2-R1: chave só ao provedor e troca segura do pino | `734b77e`, na mesma branch, **só local**; aprovada tecnicamente pelo CTO em 26/12/2026 para a validação física interna, autorizada pelo PO, pelo iPhone dele (opção C): caminho HTTPS privado pronto (ADR-0012); faltam assinatura e aparelho. Mapa real da Stadia abre no simulador iOS após corrigir a leitura do estilo (`4fb2cf1`) | `SESSION_2026-12-26_CTO_REVIEW_014_B_2_R1.md`; matriz em `SESSION_2026-12-28_VALIDACAO_IPHONE.md` |
| 3.2.5, rota do dia e aviso pelo WhatsApp (pedido do PO) | na `feat/rota-do-dia-whatsapp`, que contém a 014-B.2; aguarda o CTO | `LAST_SESSION.md` |

Backend: 10 módulos (`platform`, `identity`, `users`, `vehicles`, `addresses`, `routes`, `subscriptions`, `routing`,
`optimization`, `geocoding`), 19 migrações Flyway, contrato em `docs/api/openapi.json`. App em `apps/mobile`.

**Stack:** Java 21 · Spring Boot 4.2 · PostgreSQL 18/PostGIS 3.7 · Flyway · OSRM v26.11.0 self-hosted · OR-Tools
9.15.6755 · Flutter 3.50.3 · Riverpod 3 · Dio 5 · swagger_parser 2.4.0 (Drift só no 3.4).

## Decisões ativas

- **ADRs:** 0001–0009 aceitas (0009 com aceite técnico na CTO REVIEW 010). **0010 (sessões revogáveis, exportação e
  exclusão): aceite técnico do CTO, aceite do PO pendente.** **0011 (confirmação vinculada à versão revisada): aceita
  pelo CTO e pelo PO, na `main`; com a persistência da tentativa (US-1220) e as correções da revisão.**
- **Roteamento self-hosted:** matriz cobrada por elemento é inviável (100 paradas ≈ US$ 51 por otimização no Google);
  ver `docs/architecture/COST_MODEL.md`. Mapa carregado: recorte SP + Campinas.
- **Geocodificação:** CNEFE de São Paulo + Campinas, carregado localmente e fora do Git (`infrastructure/geocoding/`).
- **Otimização:** proposta assíncrona, nunca aplicada sozinha; reotimização não relaxa restrição obrigatória sem decisão.
- **Entrada de endereços:** rascunho só em memória; no aparelho fica só a tentativa de confirmação sem resultado, por conta e sem endereço, gravada antes do envio (US-1220); a rota criada usa `Idempotency-Key`; a conferência só confirma o lote
  que a pessoa revisou; conflito entre aparelhos é decidido por ela. Lote que pode já estar numa rota fica bloqueado até
  a recuperação da tentativa decidir (`NOT_APPLIED` ou a rota); o `GET` do lote não libera (ADR-0011). O limite de paradas no app é estimativa: só o excesso certo bloqueia.
- **Conferência:** local, grupo e separação só com decisão da pessoa. Cada gravação usa a versão atual; resposta incerta
  leva a uma consulta ao mesmo lote, nunca a reenvio. Sem resultado comprovado, lote, linhas e destino ficam bloqueados (`draftLocked`). A busca é local e não muda o lote.
- **Ajuste no mapa (014-B):** só aparece com chave local (`config/map.local.json`, só em `dev`); sem ela, `mapSurfaceProvider` é nulo. A chave usa `setCustomHeaders` com a origem do provedor, antes do estilo; nunca `setHttpHeaders`. Um novo toque ou a perda do mapa desfaz a escolha; o ponto só vale com o pino aplicado. O ponto vale para a conta, o lote, a
  versão e a linha de quando o mapa abriu; vai com 6 casas e `remember: false`. O centro do mapa nunca é uma escolha.
- **Etiqueta:** OCR no aparelho, foto apagada após a leitura, dúvida vira pergunta e nunca palpite. Na sequência, cada
  encomenda é aceita uma a uma e a sessão só entra no rascunho ao revisar; com pendência na conferência, a câmera não abre.
- **Telefone do cliente (ADR-0013, proposta):** só no aparelho, por conta e dia; a pessoa envia a mensagem no WhatsApp.
- **Login:** Google e Apple entram no MVP, desligados até haver credenciais. Tema claro por padrão.
- **Regras críticas:** `CLAUDE.md`.

## Bloqueios e pendências do PO

- Licença comercial do CNEFE a confirmar (bloqueia produção).
- Aparelho físico e etiquetas autorizadas para a US-1211.
- 014-B.2: conta e chave de desenvolvimento da Stadia, e celular físico para a validação. Plano pago antes de piloto
  (`docs/research/MAP_PROVIDERS.md`).
- US-1220: definir o prazo do registro junto com a retenção do servidor (30 dias é proposta; vencer não prova que o envio
  falhou) e se a garantia de gravação em disco exige outro armazenamento (ADR-0011). Regras em uso (sair da conta não apaga; lote removido só sai com
  descarte da pessoa). **O piloto não está liberado:** falta reinício em aparelho físico (e iOS, se entrar no piloto).
- Aceite da ADR-0010; credenciais Google/Apple; provedor de e-mail; domínio para links.
- Retenção: mecanismo do servidor pronto e desligado; lotes abandonados na US-1209. Pendências jurídicas em
  `docs/security/PRIVACY_BY_DESIGN.md` §7.
- Valores dos planos pagos, atalho de entrega em 1 toque, exemplos reais de listas, autocompletar de CEP (RF-04.1).
- GitHub MCP (token) e PostgreSQL MCP: `docs/tooling/MCP_SETUP.md`.

## Próxima ação

CTO: revisar a branch `feat/rota-do-dia-whatsapp` e a ADR-0013. Depois, retomar a validação física da 014-B.2 no iPhone
(`SESSION_2026-12-28_VALIDACAO_IPHONE.md`). A 3.3 não foi iniciada.

## Mapa de documentos

Visão `docs/product/PRODUCT_VISION.md` · requisitos `docs/product/PRD.md` · planos `docs/product/PLANS.md` · arquitetura
`docs/architecture/ARCHITECTURE.md` · dados `docs/architecture/DATA_MODEL.md` · custos `docs/architecture/COST_MODEL.md` ·
otimização `docs/architecture/OPTIMIZATION_PLAN.md` · integração `docs/architecture/INTEGRATION_REQUIREMENTS.md` · design
`docs/architecture/DESIGN_SYSTEM.md` · plano mobile `docs/architecture/MOBILE_IMPLEMENTATION_PLAN.md` · API
`docs/api/API_CONTRACTS.md` · ADRs `docs/adr/` · segurança `docs/security/` · pesquisa e medições `docs/research/` · OSRM
`infrastructure/routing/README.md` · app `apps/mobile/README.md` · roadmap `docs/ROADMAP.md` · backlog `docs/BACKLOG.md`.
