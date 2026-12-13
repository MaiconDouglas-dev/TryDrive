# Última sessão — 2026-12-12 (Fase 1, ciclo 3: perfil e veículos)

_Handoffs anteriores: [ciclo 2](SESSION_2026-12-12_FASE1_CICLO2.md) · [ciclo 1](SESSION_2026-12-12_FASE1_CICLO1.md) · [Fase 0](SESSION_2026-12-12_FASE0.md)._

## HANDOFF — CHATGPT CTO

**Projeto:** Delivery Intelligence (nome interno provisório). Repositório privado `MaiconDouglas-dev/TryDrive`.

**Fase atual:** Fase 1 — Core Backend. Ciclo 3 (US-301 perfil, US-302 veículos) concluído localmente no branch
`feat/profile-vehicles`. Ciclos 1 e 2 já estão na `main` com CI verde.

**Objetivo da sessão:** perfil e preferências do entregador e cadastro de veículos com custo estimado por km,
com isolamento estrito por usuário e o primeiro teste automatizado de acesso cruzado (BOLA).

**Implementação realizada:**
- **Migração V3:** `user_profile` (PK = `user_id`, preferências com CHECKs) e `vehicle` (faixas validadas também
  no banco, `archived_at`, índice parcial de ativos). FKs para `app_user` com `ON DELETE CASCADE`.
- **`platform` (compartilhado):** `CurrentUser` (resolvido do `sub` do JWT por um argument resolver),
  `NotFoundException` → 404 `NOT_FOUND`, `ConflictException` → 409 (inclui `VERSION_CONFLICT` e falha de lock
  otimista do JPA), `InvalidInputException` → 400 `VALIDATION_FAILED` + `field`, num `@RestControllerAdvice` global.
- **Módulo `users`:** `GET /api/v1/me` devolve o perfil, ou os padrões (pt-BR, Google Maps, tema do sistema,
  120 s por parada) sem gravar nada. `PUT /api/v1/me` cria ou substitui, com `version` opcional.
- **Módulo `vehicles`:** CRUD em `/api/v1/vehicles`. Custo/km = preço da energia ÷ consumo, com 2 casas de
  centavo (`FUEL_ONLY`), ou o valor do usuário (`OVERRIDE`, que pode incluir manutenção), ou `UNKNOWN`. Resposta traz
  a unidade de energia (litro, m³, kWh), `routingProfile: "car"` e avisos (`MOTORCYCLE_ROUTED_AS_CAR`,
  `COST_PER_KM_UNKNOWN`). DELETE arquiva. Teto anti-abuso de 20 veículos ativos (configurável, não é limite de plano).
- **Anti-BOLA por construção:** `VehicleRepository` estende `Repository` (não `JpaRepository`) e só tem buscas com
  `userId`; esquecer o filtro não compila. Perfil não tem id na URL.

**Arquivos criados (services/backend/src):**
- `main/resources/db/migration/V3__profile_and_vehicles.sql`
- `platform/{CurrentUser, NotFoundException, ConflictException, InvalidInputException}.java`,
  `platform/web/{CurrentUserArgumentResolver, WebConfiguration, ApiExceptionHandler}.java`
- `users/{package-info}`, `users/domain/{UserProfile, NavApp, Theme, DeliveryPlatform, Text}`,
  `users/application/ProfileService`, `users/infra/UserProfileRepository`, `users/api/ProfileController`
- `vehicles/{package-info}`, `vehicles/domain/{Vehicle, VehicleType, FuelType, CostPerKm}`,
  `vehicles/application/VehicleService`, `vehicles/infra/{VehicleRepository, VehicleProperties}`,
  `vehicles/api/VehicleController`
- Testes: `TestUsers`, `users/domain/UserProfileTest`, `users/api/ProfileIT`, `vehicles/domain/VehicleTest`, `vehicles/api/VehicleIT`

**Arquivos modificados:** `docs/api/API_CONTRACTS.md`, `docs/architecture/DATA_MODEL.md`, `docs/BACKLOG.md`,
`CHANGELOG.md`, `README.md`, `CLAUDE.md`.

**Decisões técnicas (para revisão):**
1. **PUT em vez de PATCH** para `/me` e `/vehicles/{id}`. O app sempre tem o objeto inteiro; PUT elimina a
   ambiguidade "ausente × null" sem nova dependência (JsonNullable). Muda o contrato da Fase 0.
2. **Custo/km com 2 casas de centavo** (`numeric(10,2)`), não centavo inteiro: é uma taxa; arredondar erraria até
   ~3% numa moto (R$ 6,29 ÷ 38 km/l = 16,55 ¢/km). Valores cobrados continuam em centavos inteiros.
3. **Custo calculado na leitura, não armazenado**: só o override é persistido. Evita valor derivado desatualizado.
   O "calculado" cobre só combustível; manutenção/depreciação entram pelo override até o módulo Finance.
4. **Arquivar em vez de apagar veículo**: rotas futuras referenciam o veículo para o histórico de custo.
5. **Perfil sem e-mail**: o e-mail é do módulo identity; expor exigiria dependência `users → identity`. Fica para
   quando houver necessidade real (ex.: tela de conta).
6. **Perfil criado na primeira gravação**, não no cadastro: evita acoplar identity → users ou introduzir eventos
   agora.

**Alternativas consideradas:** PATCH com JSON Merge Patch (mais flexível, exige distinguir ausente/null);
evento `UserRegistered` via Spring Modulith para criar o perfil (adiado: exige tabela de publicação de eventos);
`cost_per_km_cents` inteiro (rejeitado pela perda de precisão).

**MCPs utilizados:** Context7 — Hibernate ORM (mapeamento de arrays `String[]` para coluna array do PostgreSQL).

**Engenharia reversa:** não aplicada (ciclo sem alvo externo).

**Testes executados:** `./mvnw -B verify` → **BUILD SUCCESS**, 39 unitários + 39 de integração, 0 falhas.
- Unitários novos (12): custo/km calculado e com override, desconhecido, avisos, unidade de energia, faixas por
  campo, falha de validação não altera o veículo; padrões do perfil, normalização de texto, idioma inválido,
  tempo de atendimento fora da faixa, caracteres de controle.
- `ProfileIT` (5): 401 sem token; padrões antes de salvar e persistência depois; `version` desatualizada → 409;
  valores inválidos → 400 com `field`; cada usuário só vê o próprio perfil.
- `VehicleIT` (9): 401; criação com custo 16,55 e aviso de moto; override e ordem da lista; PUT com versão e
  conflito; validação com `field`; DELETE arquiva (some da API, fica no banco); teto de veículos → 409;
  **outro usuário recebe 404 em GET, PUT, DELETE e lista vazia, igual a um id inexistente**; id malformado → 400.
- Bug achado pelos testes e corrigido: `Set.of().contains(null)` lança NPE; validação passou a usar stream.

**Estado atual:** API com autenticação, perfil e veículos. Nada commitado no branch `feat/profile-vehicles`.

**Problemas encontrados / riscos:**
- Teto de veículos tem corrida: dois POST simultâneos podem passar de 20 por um. Irrelevante como anti-abuso.
- Sem `DELETE /me` (exclusão de conta) — necessário antes do lançamento (LGPD); planejado com a política de retenção.
- Erros de Bean Validation/JSON inválido usam o ProblemDetail padrão do Spring (sem `code`). Padronizar quando o
  app mobile começar a consumir.

**Decisões pendentes:**
1. Aprovar PUT em vez de PATCH (decisão 1) e custo/km com 2 casas (decisão 2).
2. Pendentes do ciclo 2: provedor de e-mail (US-204) e aceite dos riscos de identity.
3. Merge do `feat/profile-vehicles` em `main` e push.

**Próxima etapa sugerida:** Ciclo 4 — endereços (US-401 a US-404): parser de endereço brasileiro (logradouro,
número, complemento, bairro, cidade, UF, CEP, id da encomenda), normalização, detecção de duplicados e alertas
(incompleto, CEP incompatível), sem geocodificação ainda.

**Contexto técnico para revisão:** `vehicles/domain/Vehicle.java` (validação e custo/km);
`vehicles/infra/VehicleRepository.java` (anti-BOLA por construção); `platform/web/ApiExceptionHandler.java`;
`db/migration/V3__profile_and_vehicles.sql`; `vehicles/api/VehicleIT.java` (teste de acesso cruzado).
