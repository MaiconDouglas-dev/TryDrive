# Engenharia Reversa — Repositório de referência

_Investigado em 2026-12-12. Nada foi modificado nem executado além de leitura de arquivos e `claude mcp list`._

## 1. O que foi encontrado
Não existe um clone git local dedicado. O recurso de engenharia reversa instalado no ambiente é o
**REA — Reverse Engineer Anything**:

| Item | Local | Detalhe |
|---|---|---|
| Pacote npm `rea-agents` 6.8.0 (MIT) | `~/.local/share/fnm/node-versions/v24.22.2/installation/lib/node_modules/rea-agents` | Repositório oficial: github.com/morluto/rea; CLI `rea` |
| Servidor MCP `rea` | registrado no escopo de usuário do Claude Code | Status: ✔ Connected (`rea mcp`) |
| Skill `reverse-engineer-anything` (v49, 229 ferramentas) | `~/.claude/skills/reverse-engineer-anything/` | SKILL.md + 7 guias em `references/` |

**Pendente de confirmação do PO:** se "o repositório de engenharia reversa" mencionado é outro
(ex.: um repo privado no GitHub), informar o caminho/URL.

## 2. Finalidade e metodologia (do README, SKILL.md e DISCLAIMER)
- Ferramenta MCP + CLI para inspecionar **artefatos distribuídos** (binários nativos, APK, IPA, Electron/JS,
  .NET, WASM, SQLite, capturas HAR) e **comportamento em runtime** (browser, Electron, processos), sem código-fonte.
- Cada resultado traz **Evidence** com IDs, cobertura e limitações; conclusões devem separar
  **observação / inferência / desconhecido**.
- Fluxo recomendado: rotear pelo tipo de alvo → começar por resumo → aprofundar só onde há pergunta
  concreta → manter um **ledger de achados** (conclusão ↔ Evidence ID ↔ confiança ↔ lacunas).
- Para investigações amplas: checklist de perguntas, decomposição em perguntas independentes,
  revisão final marcando cada pergunta como respondida/parcial/aberta.
- O próprio projeto **não suporta**: contornar DRM/licença/proteções, burlar autenticação ou bot
  protection, copiar software proprietário ou seus ativos. Autorização de inspecionar ≠ autorização de executar/interceptar.

## 3. Ferramentas relevantes para este produto
| Uso no nosso projeto | Ferramenta REA | Condição ética/legal |
|---|---|---|
| Auditar **nosso próprio** APK (tamanho, permissões, assinatura, segredos embutidos por engano) | `inspect_android_package`, `inspect_apk_signature`, `inspect_artifact` | Livre — artefato próprio |
| Verificar que o build Flutter release não vaza strings/endpoints | `identify_flutter_build`, `inspect_dart_aot`, `search_strings` | Livre — artefato próprio |
| Inspecionar o SQLite local do nosso app (offline) | `inspect_sqlite_database` | Livre — dados sintéticos |
| Comparar versões do nosso app (regressões) | `compare_application_versions`, `compare_artifacts` | Livre |
| Observar UX pública de concorrentes (sites/landing pages) | `capture_web_screenshot`, `inspect_web_page` | Apenas páginas públicas, sem login, respeitando termos |
| Benchmark de experiência de concorrentes | uso manual dos apps pelo PO | Sem descompilar apps de terceiros sem análise jurídica |

**Não faremos**, salvo autorização expressa e análise jurídica: descompilar APKs de concorrentes,
capturar/replicar APIs privadas, extrair chaves, contornar proteções, copiar código ou assets.

## 4. Aprendizados aplicados ao projeto
1. **Evidence ledger** → adotado nos benchmarks: todo número publicado aponta para o arquivo de resultado,
   commit, máquina e dataset. "Não invente resultados" vira processo.
2. **Observação vs. inferência vs. desconhecido** → seção obrigatória em `COMPETITOR_ANALYSIS.md` e nos handoffs.
3. **Summary-first, aprofundar sob pergunta** → mesma regra para investigação de código e de fornecedores.
4. **Verificação independente** → validador de rotas independente do solver (ADR-0005).
5. **Auditoria do próprio artefato** → item de backlog na Fase 4 (pré-beta): inspecionar o APK release com REA.

## 5. Limitações
- Análise nativa profunda exige Hopper/Ghidra/IDA (não verificados neste ambiente; não necessários agora).
- Android profundo requer JADX/Java configurados (Java 21 presente; JADX não verificado).
- REA evolui rápido; a skill pode descrever ferramentas ausentes na versão instalada — usar a lista real de tools.
