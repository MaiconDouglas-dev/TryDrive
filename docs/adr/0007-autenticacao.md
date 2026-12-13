# ADR-0007 — JWT curto + refresh token opaco rotativo
**Status:** Aceita · 2026-12-12 (aprovada pelo PO)
**Decisão:** Access JWT ~15 min (assinado com chave assimétrica, `kid` para rotação); refresh opaco aleatório (armazenado como hash), ~30 dias, rotação a cada uso, detecção de reuso revoga a família; logout revoga; "sair de todos" revoga tudo. Senhas com Argon2id (ou bcrypt) via `PasswordEncoder` do Spring Security.
**Alternativas:** sessão com cookie (ruim para mobile); provedor externo (Keycloak/Auth0/Firebase) — adiado por custo/lock-in, reavaliar.
**Consequências:** Implementação própria exige testes de segurança cuidadosos; rate limit nos endpoints de auth.
