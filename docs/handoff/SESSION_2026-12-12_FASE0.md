# Última sessão — 2026-12-12 (Fase 0)

## HANDOFF — CHATGPT CTO

**Projeto:** Delivery Intelligence (nome interno provisório).

**Fase atual:** Fase 0 — Discovery & Foundation (concluída; aguardando aprovação para Fase 1).

**Objetivo da sessão:** Auditar ambiente, identificar o repositório de engenharia reversa, configurar MCPs
prioritários, pesquisar tecnologias/custos, delimitar MVP e criar a documentação fundamental. Sem código de produto.

**Implementação realizada:** Criado repositório local `~/Developer/delivery-intelligence` (git init, branch
`main`, sem remoto, sem commits de código) contendo apenas documentação e configuração segura.

**Arquivos criados:** `CLAUDE.md`, `README.md`, `CHANGELOG.md`, `.gitignore`, `.env.example`, `.mcp.json`;
`docs/product/{PRODUCT_VISION,PRD}.md`; `docs/architecture/{ARCHITECTURE,DATA_MODEL,COST_MODEL}.md`;
`docs/api/API_CONTRACTS.md`; `docs/research/{COMPETITOR_ANALYSIS,REVERSE_ENGINEERING,ENVIRONMENT_AUDIT}.md`;
`docs/security/{THREAT_MODEL,LGPD_REQUIREMENTS}.md`; `docs/tooling/MCP_SETUP.md`; `docs/adr/README.md` + ADRs 0001–0008;
`docs/ROADMAP.md`; `docs/BACKLOG.md`; `docs/handoff/{PROJECT_CONTEXT,LAST_SESSION,HANDOFF_TEMPLATE}.md`.

**Arquivos modificados:** nenhum arquivo pré-existente foi alterado (configuração MCP de usuário intacta).

**Decisões técnicas (todas em status Proposta):**
1. Monólito modular Spring Boot, package by feature, fronteiras testadas (ADR-0001).
2. Java 21 LTS + Spring Boot 4.x (4.2.0 é a última estável) + Maven Wrapper (Maven não instalado) (ADR-0002).
3. **Matriz e rotas via OSRM self-hosted** — APIs por elemento são inviáveis: (n+1)² elementos; 100 paradas
   ≈ 10.201 elementos ≈ US$ 51 por otimização no Google Route Matrix Essentials (ADR-0003, COST_MODEL).
4. Seis responsabilidades geográficas separadas em portas (ADR-0004).
5. OR-Tools 9.15.x (artefato macOS arm64 existe) + validador independente + baseline NN; não usar 10.0.0-rc1 (ADR-0005).
6. Flutter 3.50.3 + Riverpod + Drift + MapLibre, offline-first (ADR-0006).
7. JWT 15 min + refresh opaco rotativo com detecção de reuso (ADR-0007).
8. Entitlements configuráveis, sem preços no código (ADR-0008).
9. Estado de entrega por encomenda; estado da parada derivado; recurso alheio ⇒ 404.
10. Estrutura de repositório enxuta: sem pastas vazias; migrações junto do backend; `infrastructure/database` removido.

**Alternativas consideradas:** microsserviços; Java 25; Gradle; Google/Mapbox/Geoapify para matriz;
Valhalla/GraphHopper (benchmark na Fase 2); Timefold/heurística própria; Bloc/Isar/Hive; sessão por cookie / IdP externo.

**MCPs utilizados:** Context7 (validar sintaxe `${VAR}` do `.mcp.json` na doc do Claude Code — funcionou);
WebSearch (versões, preços, concorrentes); consultas diretas ao Maven Central e à API pública do GitHub para versões.
Status: Context7 ✅, Playwright ✅ (pré-existente, `@latest` não fixado), REA ✅, chrome-devtools ✅,
GitHub MCP ⏳ (configurado read-only no projeto, falta token), PostgreSQL MCP ⏸️ (Fase 1), Figma/Sentry ⏸️.

**Engenharia reversa:** Recurso encontrado = REA (`rea-agents` 6.8.0, MIT, github.com/morluto/rea) + skill
`reverse-engineer-anything` v49 + MCP `rea` conectado. Lidos README, DISCLAIMER e SKILL.md. Aplicado:
ledger de evidências, separação observação/inferência/desconhecido, validação independente,
auditoria futura do nosso próprio APK. Não usado contra apps de terceiros.

**Testes executados:** nenhum teste de software (não há código). Verificações: `python3 -m json.tool .mcp.json` OK;
`claude mcp list` (estado acima); consultas de versão no Maven Central.

**Estado atual:** Apenas documentação. Nada executável. Docker daemon parado. Flutter ausente.

**Problemas encontrados:**
- Preços de fornecedores vêm parcialmente de fontes secundárias/páginas não datadas — marcados "verificar".
- RotaZapZap, VamAI e Routal não encontrados/pesquisados.
- Requisitos de RAM do OSRM para o Brasil inteiro desconhecidos (hipótese: não cabe bem em 16 GB) — medir.
- `gh` CLI autenticado com escopo `repo` amplo (não utilizado para escrita).
- Termos de uso de ViaCEP/BrasilAPI e de cache do Google não verificados.

**Decisões pendentes (PO/CTO):**
1. Aprovar ADRs 0001–0008 (principalmente 0003: roteamento self-hosted).
2. Confirmar se o REA é o "repositório de engenharia reversa" esperado.
3. Local do projeto (`~/Developer/delivery-intelligence`) e criação de repositório remoto (privado?).
4. Criar o token fine-grained read-only do GitHub MCP.
5. Pacote Java base provisório (`br.dev.deliveryintelligence`).
6. Política de retenção de dados de destinatário (sugestão 30 dias) — para jurídico.
7. Autorização para a Fase 1.

**Próxima etapa sugerida:** Fase 1, item 1: scaffold do backend (Spring Boot + Maven Wrapper + Compose
PostGIS + Flyway V1 + CI) e, em paralelo, spike de 1 dia na Fase 2 para medir OSRM com extrato do Sudeste
no M5 — é o maior risco técnico-financeiro. Não iniciado.

**Contexto técnico para revisão:** `docs/architecture/COST_MODEL.md` §2–3 (tabelas de custo),
`docs/architecture/DATA_MODEL.md` (ER), `docs/product/PRD.md` §4 (máquina de estados), `docs/api/API_CONTRACTS.md`.
