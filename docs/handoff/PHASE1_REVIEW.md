# Revisão da Fase 1 — Core Backend

_2026-12-13 · Para revisão do CTO e aprovação do PO antes da Fase 2. Não avançar sem aprovação._

## Critério de saída do roadmap
> Fluxo "importar colagem → paradas → ordem manual" via API, testes verdes no CI.

**Atendido.** Pela API: cadastrar e entrar → colar lista → revisar linhas → criar rota → commit em paradas e
encomendas → reordenar (com versões) → executar entregas com estados validados. CI verde a cada merge na `main`.

## O que foi entregue (7 ciclos)
| Ciclo | Entrega | Backlog |
|---|---|---|
| 1 | Spring Boot 4.2 / Java 21, PostGIS 18 multi-arch, Flyway, segurança negar-por-padrão, Testcontainers, CI | US-101 |
| 2 | Identity: Argon2id, JWT RS256 15 min, refresh opaco rotativo com detecção de reuso, logout(-all), rate limit | US-201–203, 205 |
| 3 | Perfil/preferências e veículos com custo/km; base de BOLA (`CurrentUser`, repositórios só com dono) | US-301, 302 |
| 4 | Parser de endereço BR, problemas, duplicidades, agrupamento em paradas, importação por colagem; benchmark | US-401, 403 |
| 5 | Rotas, paradas, encomendas, versões imutáveis, ordem manual, planejamento por parada, estados + eventos + idempotência | US-404, 501–504 |
| 6 | Planos/entitlements/assinaturas como dados; `route.max_stops` aplicado (Free = 20) | US-901 |
| 7 | Varredura automática de autenticação e BOLA em todos os endpoints; máscara de PII nos logs; erros padronizados | US-1001, 1002 |

**Números:** 7 módulos (`platform`, `identity`, `users`, `vehicles`, `addresses`, `routes`, `subscriptions`),
6 migrações, 27 endpoints, **193 testes unitários + 76 de integração** (`./mvnw verify`), fronteiras entre módulos
verificadas pelo Spring Modulith.

## Controles de segurança implementados (THREAT_MODEL)
| Ameaça | Controle na Fase 1 | Evidência |
|---|---|---|
| Brute force / credential stuffing | Rate limit por IP (30/min) e por conta (5 falhas/15 min); Argon2id; resposta neutra; tempo igualado | `AuthFlowIT`, `AuthRateLimitIT` |
| Roubo de refresh token | Rotação a cada uso; reuso revoga a família; só hash no banco | `AuthFlowIT` |
| Token forjado/expirado/de outro emissor | RS256 + validação de emissor e expiração | `ForgedTokenIT` |
| **IDOR/BOLA** | Escopo sempre do token (`CurrentUser`); repositórios sem `findById`; 404 igual a inexistente | **`ApiSecuritySweepIT`**: inventário completo, 401 em todo endpoint não público, intruso recebe 404 em todas as 14 operações com id e nada muda |
| Endpoint novo sem proteção | Inventário obrigatório: rota nova quebra o build até ser classificada e coberta | `ApiSecuritySweepIT#inventoryIsFullyClassified` |
| Adulteração/duplicação de eventos offline | Transições validadas no servidor; evento append-only com horário do dispositivo e do servidor; `Idempotency-Key` | `ParcelStatusTest` (49 combinações), `RouteIT` |
| PII em logs | Logs só com IDs; **máscara** de e-mail, JWT, Bearer, `senha=`, `token=`, CEP, CPF/CNPJ, telefone, refresh token e valores ecoados pelo PostgreSQL | `LogMaskerTest`, **`LogPrivacyIT`** (fluxo completo sem vazamento; log descuidado sai mascarado) |
| Vazamento por mensagens de erro | RFC 9457 com `code`; sem ecoar valores do cliente; 500 genérico | `ErrorFormatIT` |
| Mass assignment | DTOs explícitos (records), nenhuma entidade exposta | revisão de código |
| Abuso de recursos | Limites de texto/linhas na importação, teto de veículos e paradas, entitlements | `ImportIT`, `VehicleIT`, `EntitlementsIT` |
| Segredos no repositório | Chave JWT só por variável de ambiente; `prod` não sobe sem ela | `ProdProfileIT`, `JwtConfigurationTest` |

## O que NÃO foi feito na Fase 1 (e por quê)
| Item do roadmap | Situação | Motivo |
|---|---|---|
| Reset de senha (US-204) e verificação de e-mail | Bloqueado | Exige provedor de e-mail (custo) — decisão do PO |
| Importação CSV (US-402) | Adiado | P1; precisa de leitor CSV e mapeamento de colunas |
| PostgreSQL MCP somente leitura | Não configurado | Exige escolher/avaliar um servidor MCP e criar usuário read-only no banco de dev; pede aprovação |
| Exclusão de conta e retenção (US-1003) | Pendente | Depende da política de retenção (LGPD, jurídico) |
| Endereço compartilhado entre rotas, geocodificação, coordenadas PostGIS | Fase 2 | Depende do motor de geolocalização |

## Riscos conhecidos
- **Qualidade do parser medida só com dados sintéticos** (números otimistas). Precisa de listas reais.
- Rate limit e limites em memória: valem para uma instância só.
- Sem expurgo de dados de destinatários (lotes, paradas) nem da localização nos eventos.
- Logs estruturados (JSON), se ligados no futuro, não passam pela máscara do padrão de texto — tratar junto.
- Valores dos planos pagos são hipóteses.

## Decisões pendentes do PO (consolidado)
1. Provedor de e-mail transacional (desbloqueia reset de senha e verificação).
2. Valores dos planos pagos e do passe diário (`docs/product/PLANS.md`); 403 para bloqueio de plano.
3. Atalho de entrega em 1 toque (`PENDING → DELIVERED`) ou manter os 3 passos do PRD.
4. Trava de parada = posição atual; "parada = mesmo prédio"; importação sem rota; PUT em vez de PATCH.
5. Retenção: lotes de importação (sugestão 7 dias se não usados), dados de destinatários (sugestão 30 dias), eventos.
6. Aceite dos riscos de identity no MVP (enumeração no cadastro, bloqueio de conta por terceiros).
7. Exemplos reais de listas e etiquetas (com consentimento) para medir o parser.
8. Autorizar a configuração do PostgreSQL MCP somente leitura.

## Proposta para a Fase 2 (Routing Engine) — aguardando aprovação
1. OSRM regional (ex.: estado de SP) em Docker, medindo RAM real no Mac de 16 GB.
2. Portas de geocodificação/roteamento/matriz (ADR-0002) com adapter OSRM.
3. Benchmark de 2–3 geocodificadores com endereços sintéticos (custo e acerto).
4. OR-Tools com validador independente e estratégia de referência; benchmarks 10/20/50/100/200 paradas.
5. Reotimização preservando paradas visitadas e travadas (as regras já existem no domínio da rota).
