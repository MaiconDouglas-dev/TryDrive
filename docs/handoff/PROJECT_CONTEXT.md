# Contexto do Projeto (para novas sessões de IA)

_Atualizado: 2026-12-23 · Fase atual: **3 — Mobile MVP; CTO REVIEW 012 (3.2.1 bordas + 3.2.2) na `main` (`2204da6`); correções da leitura de etiqueta na `main` (`261386e`); CTO REVIEW 012-R1 na `main` (`895592a`), aguardando revisão do CTO**. 3.1.1–3.1.4 na `main` (`ee80024`; tema claro e botões do PR #1 em `878458f`). Fase 2 aprovada pelo CTO (REVIEW 007)._

**O quê:** SaaS "Delivery Intelligence" (nome provisório) — copiloto logístico para entregadores autônomos
brasileiros (Mercado Livre, Shopee, Amazon, transportadoras). Importa endereços, agrupa encomendas em paradas, ordena,
executa com estados auditáveis e (depois) otimiza, funciona offline, lembra endereços difíceis e mostra lucro real.

**Quem:** Maicon (PO, decide) · ChatGPT (CTO, revisa) · Claude (engenheiro, implementa).

**Onde:** `~/Developer/delivery-intelligence` · GitHub privado `MaiconDouglas-dev/TryDrive` · CI GitHub Actions
(`backend-ci`, `./mvnw verify`) verde em todos os merges. Fluxo: branch `feat/…` → merge fast-forward na `main` quando o
PO pede → CI → branch apagada.

**Estado (2026-12-16):**
- **Fase 1 concluída** (7 ciclos): identity, users, vehicles, addresses (parser BR + importação), routes (rotas,
  paradas, encomendas, versões, estados), subscriptions (planos/entitlements), varredura automática de BOLA, logs sem
  PII. Resumo: `docs/handoff/PHASE1_REVIEW.md`.
- **Fase 2 aprovada** em 2026-12-13. Ciclo 2.1 na `main`: porta de matriz + adapter OSRM `/table`, validador
  independente, baselines (ordem original, vizinho mais próximo). Ciclo 2.2 concluído: OSRM real (recorte
  SP + Campinas, medições em `docs/research/OSRM_MEASUREMENTS.md`), adapter `/route`, correções da CTO REVIEW 002.
  Ciclo 2.3 concluído: OR-Tools 9.15 + `RouteOptimizer` (melhor válida entre OR-Tools e baselines), obrigatório ×
  preferência, preparação da reotimização, benchmarks (`docs/research/OPTIMIZATION_BENCHMARK.md`), pesquisa de
  geocodificação (`docs/research/GEOCODING_RESEARCH.md`). **CTO REVIEW 004 (2026-12-15):** objetivo DURATION
  corrigido (contava deslocamento duas vezes), reotimização com retorno ao depósito original e sem relaxar restrição
  obrigatória sem decisão, `delete()` dos objetos nativos (RSS crescia 174 → 763 MB), janelas obrigatórias achando
  rota viável conhecida, limite de concorrência, workflow `osrm-real` endurecido, viabilidade do CNEFE (§6 de
  GEOCODING_RESEARCH.md). Download do CNEFE aguarda autorização do PO; licença comercial a confirmar.
- **Ciclo 2.5 (CTO REVIEW 005, 2026-12-15; na `main`):** 2.5.1 geocodificador (grupos espaciais,
  UF/bairro/complemento, sufixo/KM/lote, MATCHED estrito, proveniência, limiares configuráveis); 2.5.2–2.5.3
  geocodificação na importação (worker), candidatos, pino manual validado, memória privada, agrupamento confirmado pela
  geografia ou pelo usuário; 2.5.4–2.5.5 fila PostgreSQL + API assíncrona (`/routes/{id}/optimizations`), limites,
  idempotência, cancelamento, recuperação, reotimização, versões imutáveis, explicação estruturada; 2.5.6 ponta a ponta
  real 10–200 endereços (`docs/research/END_TO_END_BENCHMARK.md`), OpenAPI (`docs/api/openapi.json`), plano mobile
  (`docs/architecture/MOBILE_IMPLEMENTATION_PLAN.md`). Na `main` remota desde 2026-12-16 (`324daca`).
- **Ciclo 2.5.7 — Final Backend Hardening (CTO REVIEW 006, 2026-12-16, na `main`):**
  revisão da rota também muda com o plano (V12) e as respostas trazem a revisão atual; geocodificação com estado final
  `FAILED`, nova tentativa (`POST /imports/{id}/geocoding/retry`) e fencing das tentativas antigas (V13); chave da
  memória com bairro/UF e complemento à parte, memória ambígua só sugerida (V14); fila de otimização com fencing por
  tentativa, cancelamento que interrompe o OR-Tools, teto global sob concorrência e 400 para entradas inválidas.
  Detalhes e números: `docs/handoff/LAST_SESSION.md`.
- 10 módulos (`platform`, `identity`, `users`, `vehicles`, `addresses`, `routes`, `subscriptions`, `routing`,
  `optimization`, `geocoding`), 14 migrações Flyway (V9–V11 no ciclo 2.5, V12–V14 no 2.5.7), fronteiras verificadas pelo Spring Modulith.
- Geocodificação (2.4): CNEFE de São Paulo + Campinas carregado localmente (fora do Git; `infrastructure/geocoding/`),
  `CnefeGeocoder` com candidatos, precisão e confiança; medido em `docs/research/GEOCODING_RESEARCH.md` §8. Ligado à
  importação e às paradas no ciclo 2.5. Licença comercial do CNEFE a confirmar.
- **Fase 2 encerrada tecnicamente** (CTO REVIEW 007, sobre `3c7c2b1`).
- **Ciclo 3.1.1 — Mobile Foundation (2026-12-17, na `main`):** contrato OpenAPI fiel
  (usuário fora dos parâmetros, 201/202/204, Bearer, Problem, opcionais anuláveis), replay idempotente com aprovações
  corrigido, app Flutter em `apps/mobile` (config por ambiente, Dio, sessão com refresh único, erros RFC 9457, log
  seguro, pt-BR, cliente gerado por swagger_parser, tela técnica), CI `mobile-ci`. Roda no emulador Android 17;
  roda também no simulador iOS 27.3 (sem exceção de ATS). Na `main`.
- **Ciclo 3.1.2 — Design System, Initialization & Navigation (CTO REVIEW 008, 2026-12-17, branch
  `feat/design-system-navigation`, na `main`):** correção de sessão (geração no `TokenStore`: logout e troca de conta),
  design system (`docs/architecture/DESIGN_SYSTEM.md`), splash nativa, `AppSession` + go_router, Privacy by Design
  (`docs/security/PRIVACY_BY_DESIGN.md`), cronograma novo da Fase 3 (OCR e Apple/Google no MVP; `docs/ROADMAP.md`).
  Na `main` (`e5e4f25`).
- **Ciclo 3.1.3 — Authentication & Account Foundation (CTO REVIEW 009, 2026-12-17; na `main`,
  `81a8b8e`, revisado na CTO REVIEW 010):** par de tokens em registro único e respostas de sessão antiga barradas; recuperação de senha (V15) e login
  Google/Apple validado no servidor (V16, ADR-0009 proposta); telas de entrar, criar conta, esqueci a senha e nova
  senha. Pendências do PO: credenciais Google/Apple, provedor de e-mail, domínio para links. Handoff:
  `docs/handoff/SESSION_2026-12-17_FASE3_CICLO3_1_3.md`.
- **Ciclo 3.1.4 — Settings, Security & Privacy (CTO REVIEW 010, 2026-12-17; na `main`, `ee80024`, revisado na CTO REVIEW 011):** logout que não "volta" após falha do armazenamento; sessões revogáveis com efeito imediato (`auth_session`
  + claim `sid`, V17, ADR-0010 proposta); Ajustes, preferências (tema claro por padrão, navegação, vibração), conta, sessões por
  aparelho, métodos de acesso (Google/Apple prontos, desligados sem credenciais), Centro de privacidade, exportação
  JSON e exclusão real de conta; cliente Dart protegido contra enum `null` (`tool/patch_nullable_enums.dart`). Pendências jurídicas em
  `docs/security/PRIVACY_BY_DESIGN.md` §7. Handoff: `docs/handoff/SESSION_2026-12-17_FASE3_CICLO3_1_4.md`.
- **Ciclo 3.2.1 — Home e entrada de endereços (CTO REVIEW 011, 2026-12-18, branch `feat/home-entrada-enderecos`, sem
  push):** Home do dia com rotas e progresso reais (`GET /routes` ganhou `status`/`progress`), digitar e colar
  endereços, prévia local, verificação pela importação (`POST /imports`), nova tentativa de localização e confirmação
  na rota escolhida ou na nova rota do dia (`REJECT`). Rascunho só em memória. ADR-0010 aceita pelo CTO (aceite do PO
  pendente). Sem autocompletar de CEP (RF-04.1). Handoff: `SESSION_2026-12-18_FASE3_CICLO3_2_1.md`.
- **Correções 3.2.1 (CTO REVIEW 011-R1, 2026-12-18, na `main` em `c570f28`):** criação de rota
  por intenção com `Idempotency-Key` (V18), sem inferência pela lista do dia; destino confirmado igual ao da tela
  (lista carregando/erro bloqueia, rota sumida ou virada do dia pedem nova escolha); sucesso limpa o rascunho no
  controlador; retry de localização único; corrigir/tirar linha no mesmo lote (`PUT …/lines/{n}` com `text`).
  Retenção de lotes abandonados é decisão do PO (US-1209). Detalhes: `docs/handoff/LAST_SESSION.md`.

**Stack (ADRs 0001–0009 aceitas; 0010 aceita pelo CTO, aceite do PO pendente):** Java 21 + Spring Boot 4.2 + PostgreSQL 18/PostGIS 3.7 + Flyway (monólito
modular) · OSRM v26.11.0 self-hosted (matriz/rota) · OR-Tools 9.15.6755 · Flutter 3.50.3 + Riverpod 3 + Dio 5 + swagger_parser 2.4.0 (Drift no 3.4).

**Descoberta mais importante:** matriz cobrada por elemento é inviável (100 paradas ≈ US$ 51 por otimização no Google).
Roteamento é self-hosted. Ver `docs/architecture/COST_MODEL.md`.

**Regras críticas:** `CLAUDE.md` (isolamento por dono, endpoint novo ⇒ varredura de BOLA, logs sem PII, nada de
linha reta como métrica, nunca "ótimo" sem prova, sem push/downloads/serviços pagos sem autorização).

**Pendências do PO:** provedor de e-mail (reset de senha), valores dos planos pagos, atalho de entrega em 1 toque,
política de retenção (mecanismo pronto e desligado), exemplos reais de listas, GitHub MCP (token), PostgreSQL MCP.

**Mapa de documentos:** visão `docs/product/PRODUCT_VISION.md` · requisitos `docs/product/PRD.md` · planos
`docs/product/PLANS.md` · arquitetura `docs/architecture/ARCHITECTURE.md` · dados `docs/architecture/DATA_MODEL.md` ·
custos `docs/architecture/COST_MODEL.md` · otimização `docs/architecture/OPTIMIZATION_PLAN.md` · integração
`docs/architecture/INTEGRATION_REQUIREMENTS.md` · API `docs/api/API_CONTRACTS.md` · ADRs `docs/adr/` · segurança
`docs/security/` · pesquisa `docs/research/` · OSRM `infrastructure/routing/README.md` · roadmap `docs/ROADMAP.md` ·
app `apps/mobile/README.md` · plano mobile `docs/architecture/MOBILE_IMPLEMENTATION_PLAN.md` · backlog `docs/BACKLOG.md` · última sessão `docs/handoff/LAST_SESSION.md` ·
histórico de alterações `docs/history/` (uma linha por mudança; não fica mais no README).

- **CTO REVIEW 012-R1 (2026-12-23, na `main` em `895592a`):** dado pessoal fora do endereço e trecho
  duvidoso vira pergunta; conflito entre aparelhos decidido pelo conteúdo do servidor e pela pessoa; câmera liberada ao
  sair durante a foto; `ReadingOrder` testável. Handoff: `LAST_SESSION.md`.
- **Correções da leitura de etiqueta (2026-12-23, na `main` em `261386e`):** na dúvida, campo vazio e aviso, nunca
  palpite; sem sugerir o remetente; câmera pedida uma vez. Handoff: `SESSION_2026-12-23_LEITURA_ETIQUETA_R1.md`.
- **CTO REVIEW 012 (2026-12-18, na `main` em `2204da6`):** etapa A — conferência só confirma o
  lote revisado (resposta perdida/conflito ⇒ consulta o mesmo lote e pede nova conferência), `NO_ACTIVE_LINES` no
  servidor e estado vazio no app, paradas por `stats.stops`, destino invalidado exige escolha. Etapa B (ciclo 3.2.2) —
  "Ler etiqueta": OCR no aparelho (ML Kit embutido / Vision `pt-BR`) por canal próprio, foto apagada após a leitura,
  parser de etiqueta sem escolha silenciosa, conferência com Adicionar/Editar/Ler novamente. Câmera física e etiquetas
  reais ainda não validadas. Handoff: `SESSION_2026-12-18_CTO_REVIEW_012.md`; medições: `docs/research/LABEL_OCR_BENCHMARK.md`.