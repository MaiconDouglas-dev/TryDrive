# Threat Model (preliminar, STRIDE)

_Versão 0.1 · 2026-12-12_

## 1. Ativos
| Ativo | Sensibilidade |
|---|---|
| Credenciais e tokens do entregador | Alta |
| Endereços de destinatários + nome/telefone (dados pessoais de terceiros) | Alta (LGPD) |
| Localização do entregador (GPS, trajetos, rotina) | Alta — revela padrão de vida e segurança física |
| Memória de endereços (entradas, observações) | Média/Alta |
| Dados financeiros do entregador | Média |
| Chaves de fornecedores (geocoding, tiles) | Alta (custo financeiro) |
| Disponibilidade do motor de rotas | Média (custo e operação) |

## 2. Superfícies de ataque
API REST pública · app mobile (armazenamento local, deep links, APK descompilável) · importação CSV
(injeção, arquivos gigantes) · endpoints de sincronização · e-mail de recuperação de senha ·
dependências (supply chain) · CI/CD · banco · OSRM/serviços internos · futuros webhooks/integrações · LLM (Fase 6).

## 3. Ameaças e controles
| STRIDE | Ameaça | Controle |
|---|---|---|
| S | Credential stuffing / brute force | Rate limit por IP+conta, backoff, hash Argon2id/bcrypt, mensagens neutras |
| S | Roubo de refresh token | Rotação com detecção de reuso (revoga família), armazenamento em Keystore/Keychain (flutter_secure_storage) |
| T | Adulteração de eventos offline | Validação servidor de transições, idempotência, timestamps duplos, autorização por recurso |
| R | Usuário nega ação | `delivery_event` append-only com device/server time |
| I | **IDOR/BOLA** (acessar rota/endereço de outro) | Toda query filtrada por `user_id` do token; IDs UUID; 404 para recurso alheio; testes automáticos cross-tenant por endpoint |
| I | PII em logs | Logger com máscara; proibido logar endereço completo, nome, telefone, token; testes de log |
| I | Vazamento via APK (chaves) | Nenhuma chave paga no app; tiles com chave restrita por app/assinatura ou proxy; auditoria do APK com REA |
| I | Envio de PII a terceiros (geocoder, LLM) | Enviar apenas o endereço necessário, nunca nome/telefone; DPA/termos verificados; LLM sem PII por padrão |
| D | Otimização 200 paradas em massa (CPU) | Fila com limite por usuário, timeout, entitlements, rate limit |
| D | CSV gigante / zip bomb | Limite de tamanho/linhas, parser streaming |
| D | Abuso de custo em API paga | Cotas por usuário, alerta de orçamento, porta única |
| E | Escalada via mass assignment | DTOs explícitos, sem bind direto em entidades |
| E | Injeção SQL/CSV formula | JPA parametrizado; escape de `=+-@` em exportações CSV |
| — | Supply chain | Versões fixadas, Dependabot/renovate, verificação de checksums, SBOM futuro |

Situação dos controles após a Fase 1, com testes que os comprovam: [`docs/handoff/PHASE1_REVIEW.md`](../handoff/PHASE1_REVIEW.md).

## 4. Segurança física do entregador
Trajetos e horários revelam rotina. Não expor localização em tempo real a terceiros no MVP; não
compartilhar rotas; permissões de localização apenas "durante o uso" por padrão.

## 5. Gestão de incidentes (esboço)
Detecção (alertas Actuator/logs) → contenção (revogar tokens, rotacionar chaves) → avaliação de
impacto LGPD → comunicação à ANPD e titulares quando aplicável (prazo a confirmar juridicamente) → postmortem.

## 6. Ciclo 2.5 — novas superfícies e controles (CTO REVIEW 005)
| Ameaça | Controle | Evidência |
|---|---|---|
| BOLA nos endpoints novos (localização, memória, otimizações) | escopo pelo token; dono verificado ANTES de qualquer validação (linha alheia = 404, nunca 422); buscas com `user_id` | `ApiSecuritySweepIT` (inventário + tentativas), `ImportGeocodingIT`, `OptimizationIT` |
| Vazamento de memória de localização entre usuários | memória por `(user_id, address_key)`; nunca consultada para outro usuário; DELETE definitivo | `ImportGeocodingIT.rememberedLocationIsPrivateReusedAndDeletable` |
| Abuso de CPU (otimização ≈ 1 núcleo × limite de tempo) | 1 ativa por usuário e por rota, limite diário por plano (429), teto da fila (503), teto de execuções por instância e global | `OptimizationIT` (limites, concorrência) |
| Aplicar resultado obsoleto/inválido | revisão da rota por triggers; `STALE`; `RESULT_INFEASIBLE`; cancelado/falho não aplicável; aplicação atômica com a linha da rota travada | `OptimizationIT` |
| Corrida entre instâncias | `FOR UPDATE SKIP LOCKED`, advisory locks (por usuário no enfileiramento; global na reivindicação) | `concurrentRequests…`, `concurrentWorkers…` |
| Endereço/coordenada em log ou erro | `toString` mascarado nos tipos com endereço/ponto; erro de banco vira `UNAVAILABLE` só com a classe; worker loga só ids | `CnefeGeocoderIT.databaseFailureIsUnavailableAndNeverLogsTheAddress` |
| Pino manual malicioso/errado | cobertura (base carregada a ≤ 2 km) e encaixe na via (≤ 150 m) | `ImportGeocodingIT.manualPinIsValidated…` |

Pendências: limites por IP para `/optimizations` dependem do rate limit global; métricas (`di.optimization.*`,
`di.geocoding.*`) não expostas publicamente (`management.endpoints` só `health,info`).
