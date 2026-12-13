# MCPs e ferramentas de IA

_Atualizado em 2026-12-12._

## Estado
| MCP | Prioridade | Escopo | Status | Finalidade / permissões |
|---|---|---|---|---|
| **Context7** | Alta | usuário (`https://mcp.context7.com/mcp`) | ✅ Conectado e validado (consulta à doc do Claude Code feita nesta sessão) | Documentação atual de bibliotecas. Somente leitura. Não enviar código/segredos nas queries |
| **GitHub** (oficial, remoto) | Alta | projeto (`.mcp.json`) | ⏳ Configurado, **aguardando token** | `X-MCP-Readonly: true`; toolsets `repos,issues,pull_requests,actions`. Sem push/merge/delete |
| **Playwright** | Média | usuário (`npx -y @playwright/mcp@latest`) | ✅ Conectado (já existia) | Testes web/landing page. ⚠️ usa `@latest` — fixar versão quando houver uso real |
| **chrome-devtools** | — | usuário | ✅ Conectado (já existia) | Depuração web; não necessário agora |
| **REA** | Referência | usuário (`rea mcp`) | ✅ Conectado (já existia) | Engenharia reversa — ver `docs/research/REVERSE_ENGINEERING.md` |
| **PostgreSQL** | Condicional | — | ⏸️ Adiado para Fase 1 | Só após existir banco de dev com dados fictícios e usuário `di_readonly` |
| **Figma** | Futura | (plugin do usuário) | ⏸️ Não configurado no projeto | Quando houver protótipo |
| **Sentry** | Futura | — | ⏸️ Não configurado | Pós-lançamento; sem serviço pago sem autorização |

Nenhum MCP foi instalado ou alterado no escopo de usuário. Apenas `.mcp.json` do projeto foi criado.

## GitHub MCP — o que o PO precisa fazer
1. Criar o repositório remoto (quando decidir) — **eu não criarei recursos remotos sem autorização**.
2. Gerar um **fine-grained personal access token** em GitHub → Settings → Developer settings →
   Fine-grained tokens: acesso **apenas ao(s) repositório(s) do projeto**, permissões *read-only*
   (Contents, Issues, Pull requests, Actions, Metadata). Expiração curta (ex.: 90 dias).
3. Exportar no shell (ex.: `~/.zshrc` ou gerenciador de segredos), **nunca** no repositório:
   `export GITHUB_MCP_PAT=<token>`
4. Abrir o Claude Code dentro de `~/Developer/delivery-intelligence` e aprovar o servidor `github` do
   `.mcp.json` quando solicitado. Validar com `claude mcp list`.

O `.mcp.json` usa expansão `${GITHUB_MCP_PAT}` (sintaxe documentada em code.claude.com/docs/en/mcp).
Modo somente leitura via header `X-MCP-Readonly: true` (docs do github/github-mcp-server).
Observação: o `gh` CLI já está autenticado com escopo `repo` amplo; não o usaremos para escrita sem autorização.

## PostgreSQL MCP — plano (Fase 1)
- Pesquisar implementação mantida (candidatos a avaliar: servidores oficiais/mantidos com modo read-only).
- Conectar somente ao container local, usuário `di_readonly` com `GRANT SELECT` e `default_transaction_read_only=on`.
- Nunca apontar para produção.

## Skills disponíveis relevantes
`reverse-engineer-anything`, `context7-mcp`, `engineering:architecture` (ADRs), `engineering:system-design`,
`engineering:testing-strategy`, `engineering:code-review`, `security-review`, `design:accessibility-review`.
