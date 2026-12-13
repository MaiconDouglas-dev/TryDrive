# Última sessão — 2026-12-12 (Fase 1, ciclo 2: identity)

_Handoff anterior: [`SESSION_2026-12-12_FASE1_CICLO1.md`](SESSION_2026-12-12_FASE1_CICLO1.md)._

## HANDOFF — CHATGPT CTO

**Projeto:** Delivery Intelligence (nome interno provisório). Repositório privado `MaiconDouglas-dev/TryDrive`.

**Fase atual:** Fase 1 — Core Backend. Ciclo 2 (módulo `identity`: US-201, 202, 203, 205) concluído localmente
no branch `feat/identity`. US-204 (reset de senha) bloqueado.

**Objetivo da sessão:** autenticação real da API conforme ADR-0007: cadastro, login, access token curto,
refresh token opaco rotativo com detecção de reuso, logout, logout-all e rate limiting em `/auth/*`.

**Implementação realizada:**
- **Migração V2:** `app_user` (e-mail normalizado com CHECK, `password_hash`, `status`, `version`) e
  `refresh_token` (`family_id`, `token_hash` SHA-256, `revoked_at`/`revoke_reason` com CHECK de consistência,
  `replaced_by`, índice parcial de tokens ativos). IDs UUIDv7 gerados na aplicação (`platform/Uuid7`).
- **Domínio:** `EmailAddress` (normaliza, valida, `toString` mascarado), `PasswordPolicy` (8–128 code points,
  lista de senhas comuns, não pode ser o e-mail), entidades `AppUser` e `RefreshToken` com as regras de rotação.
- **Senhas:** `DelegatingPasswordEncoder` com Argon2id (`argon2@SpringSecurity_v5_8`) como padrão e bcrypt aceito;
  `upgradeEncoding` re-hasheia no login se os parâmetros mudarem. Login com e-mail inexistente compara contra um
  hash descartável para igualar o tempo de resposta.
- **Tokens:** access JWT RS256 (15 min, `kid`, claims `iss/sub/iat/exp/jti`, sem dado pessoal) emitido por
  `NimbusJwtEncoder` e validado pelo resource server (`NimbusJwtDecoder` + validação de emissor). Refresh opaco de
  32 bytes (30 dias), guardado só como SHA-256, buscado com `SELECT … FOR UPDATE` para impedir dupla rotação.
- **Reuso:** apresentar um refresh já trocado revoga a família inteira (`REUSE_DETECTED`) e registra um WARN só com
  IDs. A rejeição é um valor de retorno, não exceção, para a revogação não ser desfeita por rollback.
- **Rate limit:** filtro por IP em `/api/v1/auth/*` (30/min) e limite de falhas por conta (5 em 15 min); ambos
  devolvem 429 + `Retry-After`. Contadores em memória com chaves SHA-256 (sem IP/e-mail em claro).
- **Chave JWT:** `JWT_PRIVATE_KEY_PEM` (PKCS#8, RSA ≥ 2048). Em dev, sem chave, gera uma efêmera com WARN.
  No perfil `prod`, sem chave a aplicação não sobe.
- **Segurança HTTP:** POST de register/login/refresh/logout públicos; todo o resto exige Bearer; 401 com
  `WWW-Authenticate: Bearer`.

**Arquivos criados (services/backend/src):**
- `main/resources/db/migration/V2__identity.sql`
- `main/java/.../platform/{Uuid7.java, config/TimeConfiguration.java}`
- `main/java/.../identity/package-info.java`
- `identity/domain/{AppUser, RefreshToken, UserStatus, EmailAddress, InvalidEmailException, PasswordPolicy, WeakPasswordException}.java`
- `identity/application/{AuthService, TokenPair, RefreshOutcome, EmailUnavailableException, InvalidCredentialsException, TooManyAttemptsException}.java`
- `identity/infra/{AppUserRepository, RefreshTokenRepository, IdentityProperties, PasswordHashingConfiguration, JwtConfiguration, AccessTokenIssuer, AttemptLimiter, RateLimitConfiguration, AuthRateLimitFilter, RetryAfter, TokenHashing}.java`
- `identity/api/{AuthController, IdentityExceptionHandler}.java`
- Testes: `MutableClock`, `platform/Uuid7Test`, `identity/domain/{EmailAddressTest, PasswordPolicyTest}`,
  `identity/infra/{AttemptLimiterTest, JwtConfigurationTest}`, `identity/api/{AuthApi, AuthFlowIT, ForgedTokenIT, RefreshExpiryIT, AuthRateLimitIT}`

**Arquivos modificados:** `pom.xml` (resource server + `bcprov-jdk18on` 1.87), `BackendApplication.java`
(`@ConfigurationPropertiesScan`), `platform/security/SecurityConfiguration.java`, `application.yml`,
`application-prod.yml`, `SecurityConfigurationIT`, `ProdProfileIT`; docs: `API_CONTRACTS.md`, `BACKLOG.md`,
`CHANGELOG.md`, `README.md`, `CLAUDE.md`, `.env.example`.

**Decisões técnicas:**
- **Argon2id** (recomendação OWASP) com parâmetros padrão do Spring Security 5.8+. Exige BouncyCastle, que o BOM do
  Boot não gerencia: versão fixada em propriedade.
- **RS256 em vez de HS256:** a chave pública poderá ser publicada (JWKS) se outro serviço precisar validar, sem
  compartilhar segredo. `kid` já no header para rotação futura.
- **Rate limit em memória:** suficiente para uma instância (ADR-0001, monólito). Com mais de uma, migrar para Redis
  ou Postgres. Documentado em `IdentityProperties`.
- **`displayName` saiu do cadastro:** perfil pertence ao ciclo 3 (US-301); cadastro fica mínimo (minimização LGPD).
- **`token_hash` como `varchar(64)` + CHECK de tamanho**, não `char(64)`: o Hibernate valida `char` como `bpchar`
  e recusava o schema.

**Alternativas consideradas:** bcrypt (mais simples, sem BouncyCastle; rejeitado por Argon2id ser memory-hard);
Spring Authorization Server (pesado demais para um app próprio, sem terceiros); Bucket4j para rate limit (dependência
extra para algo que hoje cabe em uma classe de 60 linhas; reavaliar quando houver várias instâncias); refresh como JWT
(rejeitado: não permite revogação nem detecção de reuso sem estado).

**MCPs utilizados:** Context7 — Spring Security reference (`NimbusJwtEncoder`/`JWKSource`, `NimbusJwtDecoder.withPublicKey`,
`JwtValidators.createDefaultWithIssuer`, `Argon2PasswordEncoder.defaultsForSpringSecurity_v5_8`, `DelegatingPasswordEncoder`).
Maven Central consultado para o nome do starter do resource server no Boot 4 e a versão do BouncyCastle.

**Engenharia reversa:** não aplicada (ciclo sem alvo externo).

**Testes executados:** `cd services/backend && ./mvnw -B verify` → **BUILD SUCCESS**, 27 unitários + 25 de integração, 0 falhas.
- Unitários novos: UUIDv7 (versão, variante, ordem), e-mail, política de senha, limitador com relógio controlado, parsing de chave PEM.
- `AuthFlowIT` (13): cadastro salva só hash Argon2id; duplicado (inclusive caixa diferente) → 409; senha fraca/e-mail
  inválido → 400; login devolve JWT com `sub`=userId, RS256, `kid`, sem e-mail; refresh guardado como hash; senha
  errada e e-mail inexistente dão a mesma resposta; conta desativada não entra; rotação; **reuso revoga a família e o
  token legítimo mais novo também morre**; logout idempotente; logout-all só afeta o próprio usuário; Bearer
  obrigatório; 5 falhas → 429 mesmo com a senha certa; corpo inválido → 400.
- `ForgedTokenIT` (3): JWT assinado com outra chave, de outro emissor ou expirado → 401.
- `RefreshExpiryIT`: refresh deixa de funcionar após 30 dias (relógio controlado).
- `AuthRateLimitIT`: 4ª requisição por IP com limite 3 → 429.
- Logs dos testes conferidos: nenhum e-mail, senha ou token; só IDs. A mensagem "generated security password" sumiu.

**Estado atual:** a API autentica de verdade. Não há ainda nenhum endpoint de negócio além de `/auth/*`.
Nada commitado; o branch `feat/identity` está só local.

**Problemas encontrados / riscos:**
- **Enumeração de e-mail no cadastro:** 409 revela que o e-mail existe. A alternativa sem vazamento exige
  verificação por e-mail (bloqueada com US-204). Mitigado pelo rate limit.
- **Bloqueio de conta por terceiros:** quem souber o e-mail pode esgotar as 5 tentativas e travar o login da vítima
  por 15 min. Aceitável no MVP; evolução: limite por par IP+conta ou atraso progressivo.
- **IP atrás de proxy:** o filtro usa `remoteAddr`. Em produção atrás de load balancer, configurar
  `server.forward-headers-strategy` só confiando no proxy, senão todos os usuários compartilham o mesmo limite.
- **Access token após logout:** válido até 15 min. Aceito pela ADR-0007.
- **Limites em memória:** zeram ao reiniciar e não valem entre instâncias.
- Limpeza de refresh tokens expirados ainda não existe (tarefa agendada futura; definir junto da política de retenção).

**Decisões pendentes:**
1. Provedor de e-mail transacional (desbloqueia US-204 e verificação de e-mail) — custo, precisa do PO.
2. Aceitar os riscos acima no MVP (enumeração no cadastro, bloqueio por terceiros).
3. Merge do `feat/identity` em `main` e push (aguardando autorização).

**Próxima etapa sugerida:** Ciclo 3 — perfil e veículos (US-301, US-302): `GET/PATCH /me`, CRUD de veículos com
custo/km, isolamento por usuário (404 para recurso alheio) e o primeiro teste de BOLA.

**Contexto técnico para revisão:** `identity/application/AuthService.java` (fluxo completo e tratamento de reuso);
`identity/infra/RefreshTokenRepository.java` (lock e revogação em lote); `identity/infra/JwtConfiguration.java`;
`platform/security/SecurityConfiguration.java`; `db/migration/V2__identity.sql`; `identity/api/AuthFlowIT.java`.
