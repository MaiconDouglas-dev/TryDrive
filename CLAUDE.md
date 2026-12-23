# CLAUDE.md — Delivery Intelligence (nome interno provisório)

Copiloto logístico para entregadores autônomos brasileiros: **mais entregas, menos quilômetros, mais dinheiro no bolso.**
O nome "Delivery Intelligence" é provisório. Não criar branding, logo ou identidade visual definitiva sem aprovação.

## Papéis
- **Maicon** — Founder/PO: decisão final.
- **ChatGPT** — CTO/arquiteto: planejamento e revisão.
- **Claude** — Senior Software Engineer: implementação, testes, docs, segurança.
Mudanças arquiteturais, de regra de negócio, despesas e ações externas exigem aprovação (registrar em `docs/adr/`).

## Estado atual
**Fases 1 e 2 concluídas** (Fase 2 aprovada pelo CTO na REVIEW 007; resumo em `docs/handoff/PHASE2_REVIEW.md`). ADRs 0001–0009 aceitas; 0010 proposta. **Fase 3 (Mobile MVP): 3.1.1–3.1.3 na `main`; 3.1.4 (Ajustes, sessões revogáveis, exportação e exclusão de conta — ADR-0010) implementado, aguarda revisão**; 3.2.1 só com aprovação. Cronograma da Fase 3: `docs/ROADMAP.md`. Licença comercial do CNEFE a confirmar (bloqueia produção). Contexto: `docs/handoff/PROJECT_CONTEXT.md`.
No início da sessão ou ciclo, leia `docs/handoff/PROJECT_CONTEXT.md` e `docs/handoff/LAST_SESSION.md` se ainda não estiverem no contexto atualizado; não os releia sem necessidade.

## Arquitetura (resumo — detalhes em `docs/architecture/ARCHITECTURE.md`)
- Monólito modular: Java 21 LTS + Spring Boot (linha 4.x, versão fixada no scaffold) + PostgreSQL/PostGIS + Flyway + Maven Wrapper.
- Mobile: Flutter (Android primeiro, código multiplataforma), Riverpod, Drift (SQLite) offline-first.
- Roteamento: OSRM self-hosted (matriz/rotas) atrás de portas; OR-Tools (Java) para ordenação de paradas.
- Geocodificação, mapas, rotas, matrizes, otimização e navegação são **portas separadas** (`docs/adr/0004`).
- Sem Kubernetes, sem microsserviços, sem Redis até haver necessidade medida.

## Comandos
```
cd services/backend && ./mvnw verify     # build + unit (surefire) + integração *IT com Testcontainers (failsafe)
docker compose up -d --wait postgres     # banco de dev em 127.0.0.1:5433 (dados fictícios)
cd services/backend && ./mvnw spring-boot:run        # app em :8080 usando o compose
cd services/backend && ./mvnw spring-boot:test-run   # app com PostGIS via Testcontainers
export PATH="$HOME/development/flutter/bin:$PATH"   # Flutter 3.50.3 (clone oficial)
cd apps/mobile && flutter analyze && flutter test --exclude-tags backend   # inclui goldens (macOS); CI exclui golden
cd apps/mobile && flutter test --tags golden --update-goldens   # após mudar visual de componente
cd apps/mobile && flutter run --dart-define-from-file=config/dev.json   # emulador trydrive_api37 → API em 10.0.2.2:8080
apps/mobile/tool/generate_api.sh     # regenera o cliente Dart após exportar docs/api/openapi.json (OpenApiExportIT)
```
App: `apps/mobile/README.md`. O cliente em `apps/mobile/lib/core/api/generated` é gerado — nunca editar à mão.
Stack fixada: Spring Boot 4.2.0, Spring Modulith 2.2.0, springdoc 3.3.0, PostgreSQL 18 + PostGIS 3.7
(imagem própria `infrastructure/docker/postgis`, nativa arm64/amd64). Pacote base `br.dev.deliveryintelligence`;
cada subpacote direto é um módulo verificado por `ModularityTests`.

## Regras obrigatórias
- Package by feature; módulos sem dependência circular; domínio não importa fornecedor externo.
- Não criar módulos, classes ou telas vazias "para preencher arquitetura".
- Nunca usar distância em linha reta como métrica principal de rota (só heurística, rotulada).
- Nunca apresentar rota inválida/aproximada como ótima; sempre expor `solutionQuality`. Toda sequência passa pelo
  `RouteValidator`; restrição obrigatória (HARD) ≠ preferência (SOFT). "Distância" do OSRM = distância da rota mais rápida.
- Endereço ≠ parada ≠ encomenda. Duplicidade nunca descarta encomenda silenciosamente.
- Otimização: nunca aplicar automaticamente; resultado obsoleto (revisão do banco), cancelado, falho ou INFEASIBLE nunca vira versão; sem transação aberta durante OSRM/OR-Tools; relaxar restrição obrigatória só com aprovação por restrição + revisão da rota.
- Testes do fluxo legado rodam com `di.imports.location.required=false` (`src/test/resources/config/application.yml`); testes geográficos ligam com `@SpringBootTest(properties=…)` e usam `FakeRoutingConfiguration` (dublê do OSRM).
- Geocodificação: ponto de rua/face/localidade nunca é tratado como imóvel (`Precision.isBuilding()`); candidatos ambíguos ou de baixa confiança vão ao usuário (`AMBIGUOUS`/`NEEDS_REVIEW`), nunca escolhidos em silêncio. Dados públicos ficam no schema `geo`, sem FK para dados de usuários; endereço consultado nunca vai para log.
- Valores de planos/limites são configuração (entitlements), nunca hardcoded.
- LLM interpreta e explica; cálculos, rotas e mudanças de estado são serviços determinísticos.
- Dependência entre módulos só por interface pública no pacote raiz do módulo (ex.: `vehicles.VehicleDirectory`,
  `addresses.ImportCommits`); `ModularityTests` quebra o build caso contrário.
- Isolamento por usuário em toda query (anti-IDOR/BOLA): controllers recebem `CurrentUser`; repositórios só
  expõem buscas com `userId` (sem `findById`); recurso alheio → `NotFoundException` (404). Teste de acesso cruzado obrigatório.
- **Endpoint novo** ⇒ classificar em `ApiSecuritySweepIT.INVENTORY` e, se recebe ids, incluir na varredura de BOLA
  (o build quebra até isso ser feito).
- Logs sem endereço completo, nome/telefone de destinatário, tokens ou senhas.
- Sem dados reais em dev/test. Sem tiles/geocoders públicos de demonstração em produção.
- Sem tokens no repositório; usar variáveis de ambiente (`.env` é ignorado).
- Achado de revisão ⇒ teste de regressão ANTES da correção, rodado contra o código antigo para provar o problema.
- Downloads (dados de mapa, imagens, ferramentas) só com autorização do PO; dados geográficos ficam fora do git.
- Consultar Context7 antes de usar API de biblioteca. Não inventar APIs, versões ou benchmarks.
- **Privacy by Design (permanente, `docs/security/PRIVACY_BY_DESIGN.md`):** permissões (câmera, localização) só no
  momento do uso, com alternativa manual; OCR no aparelho e sem guardar foto de etiqueta por padrão; sem CPF de
  destinatário; sem analytics de terceiros sem aprovação; nunca declarar conformidade jurídica sem parecer.
- **App (Flutter):** cores, tamanhos, raios e durações só pelos tokens de `lib/core/design` (`DESIGN_SYSTEM.md`);
  componente novo entra no catálogo de dev e nos testes de largura/contraste. Não rodar `dart format` em
  `lib/core/api/generated` (o CI exige a saída do gerador). Sessão: toda escrita de token passa pela geração
  (`TokenStore.start/rotate/clearIfCurrent`); pedido de uma sessão nunca é repetido em outra.
  Logout só é dado como concluído quando a limpeza do armazenamento é confirmada (`LogoutMarker`).
  Operação sensível nova (conta, exportação, exclusão, vínculo) exige autenticação recente no servidor
  (403 `REAUTHENTICATION_REQUIRED`) e usa o helper de reautenticação de `features/settings`; nunca pedir senha
  antes do servidor exigir. Preferência do aparelho em `core/preferences`; da conta, no backend (`/me`).
  Ferramentas de desenvolvimento ficam em Ajustes (só em dev), nunca no fluxo de login.
- **Contrato da API:** o servidor envia `null` explícito; o cliente Dart só aguenta enum nulo por causa de
  `tool/patch_nullable_enums.dart` (roda no `generate_api.sh` e no CI; nunca regenerar sem ele). Endpoint novo entra
  no `ApiSecuritySweepIT` e, se tiver dados do titular, num `PersonalDataContributor` (exportação) e na exclusão em
  cascata.

## Eficiência de contexto e consumo de tokens (obrigatório)

- Explore somente os arquivos relevantes para a tarefa atual; utilize buscas direcionadas antes de realizar leituras extensas.
- Evite reler arquivos que não sofreram alterações e não analise todo o repositório a cada solicitação.
- Não reproduza arquivos completos nas respostas.
- Priorize ferramentas nativas e utilize MCPs somente quando necessário ou exigido pelas regras do projeto (por exemplo, Context7 para APIs de bibliotecas).
- Carregue skills sob demanda.
- Evite agentes paralelos para tarefas simples.
- Limite saídas extensas de logs, testes e comandos; preserve informações diagnósticas necessárias.
- Não realize refatorações fora do escopo solicitado; preserve os padrões arquiteturais existentes.
- Execute testes pertinentes à alteração e validações adicionais quando necessárias; mantenha os testes obrigatórios e critérios de aceitação de cada ciclo.
- Atualize os documentos de status e `docs/ROADMAP.md` ao concluir etapas relevantes. No TryDrive, as fontes de status são `docs/handoff/PROJECT_CONTEXT.md` e `docs/handoff/LAST_SESSION.md` (equivalentes a `PROJECT_STATUS.md`); não crie um documento duplicado.
- Apresente resumos objetivos das alterações, validações, problemas e próximos passos.
- Reutilize informações já disponíveis no contexto.
- Evite executar repetidamente a suíte completa após pequenas alterações: testes direcionados durante o desenvolvimento e a suíte completa (`./mvnw verify`) antes de finalizar o ciclo.

### Instruções de compactação

Ao compactar o contexto, preserve:

- Objetivo da tarefa atual.
- Decisões arquiteturais.
- Arquivos modificados.
- Erros ainda não resolvidos.
- Resultados dos testes.
- Próxima ação necessária.

Descarte logs antigos, leituras redundantes e informações que já estejam documentadas no repositório. Preserve referências aos documentos pertinentes em vez de repetir seu conteúdo.

**A eficiência de tokens não deve comprometer a segurança, a qualidade do código ou a confiabilidade da implementação.** Estas regras se aplicam a todos os ciclos, inclusive revisões e correções, e não dispensam validações, segurança, autorizações nem critérios de aceite obrigatórios.

## Git
Conventional Commits; branches `feat/…`, `fix/…`, `docs/…`. Nunca push/force-push sem autorização.
**Obrigatório (pedido do PO, 2026-12-17; local alterado em 2026-12-23):** toda alteração que vai para a `main` ganha uma linha no arquivo do mês em **`docs/history/`** (ciclo, o que mudou em linguagem simples, commits), mais recente no topo, no mesmo commit/branch da mudança. Regra e formato: `docs/history/README.md`. Sem essa linha, a mudança não está pronta para merge.
**README.md:** só o essencial do projeto, sem histórico. Atualizar quando mudar status de fase/ciclo, funcionalidade, comando, variável, stack, contagem de testes ou pendência.

## Processo por ciclo
Ler contexto → tarefa aprovada → investigar → critérios de aceitação → plano → implementar →
testes/build → revisar → linha em `docs/history/` → README se algo essencial mudou → atualizar docs, `docs/ROADMAP.md`, `docs/BACKLOG.md`, `docs/handoff/PROJECT_CONTEXT.md` e `docs/handoff/LAST_SESSION.md` quando pertinente → relatório HANDOFF (formato em `docs/handoff/HANDOFF_TEMPLATE.md`).

## Referências
Produto: `docs/product/` · Arquitetura/dados/custos: `docs/architecture/` · API: `docs/api/` ·
Segurança/LGPD: `docs/security/` · Pesquisa e engenharia reversa: `docs/research/` ·
MCPs: `docs/tooling/MCP_SETUP.md` · Roadmap/Backlog: `docs/ROADMAP.md`, `docs/BACKLOG.md`.
