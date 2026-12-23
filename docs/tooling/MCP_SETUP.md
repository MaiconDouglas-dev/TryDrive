# MCPs e ferramentas de IA

_Atualizado em 2026-12-23. Três coisas diferentes: o que o projeto **versiona**, o que foi **registrado** em 2026-12-12 e o
que está **instalado hoje** em cada máquina._

## 1. Configuração versionada (`.mcp.json`)
Só o **GitHub** oficial, remoto: `X-MCP-Readonly: true`, toolsets `repos,issues,pull_requests,actions`, token pela variável
`GITHUB_MCP_PAT`. Sem push, merge ou exclusão. Estar no arquivo não prova que esteja autenticado.

## 2. Registro histórico do escopo do usuário (2026-12-12)
Nada disto é configuração do projeto, nem garantia de disponibilidade atual.

| MCP | Registro da época | Uso e limites |
|---|---|---|
| **Context7** | conectado e validado | **Obrigatório antes de usar API de biblioteca** (`CLAUDE.md`). Somente leitura. Não enviar código nem segredos |
| **Playwright** | conectado, com `@latest` | Testes web. Fixar a versão quando houver uso real |
| **chrome-devtools** | conectado | Depuração web, sob demanda |
| **REA** | conectado | Engenharia reversa: `docs/research/REVERSE_ENGINEERING.md` |

Não configurados: **PostgreSQL** (plano abaixo), **Figma** (quando houver protótipo) e **Sentry** (pós-lançamento; serviço
pago só com autorização).

## 3. Estado local em 2026-12-23
Visto pelas ferramentas oferecidas à sessão do Claude Code, sem ler configurações nem credenciais:
- **Disponíveis na sessão:** Context7, chrome-devtools, REA.
- **Não verificados:** Playwright; autenticação do GitHub MCP; plugins, hooks, LSP e consumo do plano.

Para conferir na máquina: `claude mcp list`. Política: acesso mínimo, somente leitura quando possível, MCP só quando a
tarefa precisar ou a regra exigir.

## GitHub MCP — o que o PO precisa fazer
1. Gerar um **fine-grained personal access token** em GitHub → Settings → Developer settings →
   Fine-grained tokens: acesso **apenas ao(s) repositório(s) do projeto**, permissões *read-only*
   (Contents, Issues, Pull requests, Actions, Metadata). Expiração curta (ex.: 90 dias).
2. Exportar no shell (ex.: `~/.zshrc` ou gerenciador de segredos), **nunca** no repositório:
   `export GITHUB_MCP_PAT=<token>`
3. Abrir o Claude Code dentro de `~/Developer/delivery-intelligence` e aprovar o servidor `github` do
   `.mcp.json` quando solicitado. Validar com `claude mcp list`.

O `.mcp.json` usa expansão `${GITHUB_MCP_PAT}` (sintaxe documentada em code.claude.com/docs/en/mcp).
Modo somente leitura via header `X-MCP-Readonly: true` (docs do github/github-mcp-server).
Observação: o `gh` CLI já está autenticado com escopo `repo` amplo; não o usaremos para escrita sem autorização.

## PostgreSQL MCP — plano, ainda não executado
- Pesquisar implementação mantida (candidatos a avaliar: servidores oficiais/mantidos com modo read-only).
- Conectar somente ao container local, usuário `di_readonly` com `GRANT SELECT` e `default_transaction_read_only=on`.
- Nunca apontar para produção.

## Skills relevantes (registro de 2026-12-12)
Carregar sob demanda. `reverse-engineer-anything`, `context7-mcp`, `engineering:architecture` (ADRs), `engineering:system-design`,
`engineering:testing-strategy`, `engineering:code-review`, `security-review`, `design:accessibility-review`.
