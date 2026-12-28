# Architecture Decision Records

Formato: Contexto · Alternativas · Decisão · Justificativa · Consequências · Status.
Status possíveis: **Proposta** (aguarda PO/CTO) · Aceita · Substituída · Rejeitada.

| ADR | Título | Status |
|---|---|---|
| 0001 | Monólito modular | Aceita |
| 0002 | Stack backend: Java 21 + Spring Boot 4.x + Maven Wrapper | Aceita |
| 0003 | Roteamento self-hosted (OSRM) para matriz e rotas | Aceita |
| 0004 | Portas separadas para geocoding, mapa, rota, matriz, otimização, navegação | Aceita |
| 0005 | OR-Tools para otimização + validador independente | Aceita |
| 0006 | Mobile Flutter + Riverpod + Drift offline-first | Aceita |
| 0007 | Autenticação: JWT curto + refresh opaco rotativo | Aceita |
| 0008 | Planos via entitlements configuráveis | Aceita |
| 0009 | Login Google/Apple validado no servidor + recuperação de senha por token | Aceita (técnica: CTO REVIEW 010) |
| 0010 | Sessões revogáveis, autenticação recente, exportação e exclusão de conta | **Aceita pelo CTO** (aceite do PO pendente) |
| 0011 | Confirmação do lote vinculada à versão revisada, com recuperação que encerra a tentativa | Aceita (US-1218; CTO e PO, 2026-12-24); implementada em branch local, aguarda revisão |
| 0012 | Acesso HTTPS privado e temporário do celular de testes ao backend local | Aceita (CTO e PO, 2026-12-26); só desenvolvimento |
| 0013 | Telefone do cliente só no aparelho, para avisar pelo WhatsApp | Proposta (pedido do PO, 2026-12-28); falta o CTO |
