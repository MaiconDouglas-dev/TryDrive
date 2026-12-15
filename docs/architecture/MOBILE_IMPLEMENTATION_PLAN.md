# Plano de implementação do Mobile MVP (Fase 3)

_2026-12-15 · CTO REVIEW 005, Missão 12 · ADR-0006 (Flutter + Riverpod + Drift, offline-first) · **Plano: nada do app
foi iniciado.** A Fase 3 só começa depois da revisão final da Fase 2 e da aprovação do PO._

## 1. Objetivo e escopo
App Android primeiro (iOS mantido compilável), para o entregador: importar a lista, revisar endereços, otimizar, executar
as entregas com o celular parado e reotimizar durante o expediente — funcionando sem rede na execução.

**Telas do MVP (PRD §9):** Login/Cadastro · Home (rota do dia) · Nova rota (importar) · Revisão de endereços (incluindo
pino no mapa e candidatos) · Mapa/Resultado da otimização · Execução (próxima parada) · Detalhe da parada · Veículos ·
Configurações. **Adiadas:** onboarding rico, histórico, financeiro, planos, copiloto.

## 2. Fluxo de telas
```mermaid
flowchart LR
  L[Login/Cadastro] --> H[Home: rota do dia]
  H --> N[Nova rota: colar lista]
  N --> R[Revisão: linhas, candidatos, pino, grupos]
  R -->|commit| M[Resultado: pedir otimização]
  M -->|202 + consulta| P[Proposta: mapa, economia física, avisos]
  P -->|aplicar| E[Execução: próxima parada]
  E --> D[Detalhe da parada: encomendas, entrada, transições]
  D --> E
  E -->|reotimizar| P
  H --> V[Veículos]
  H --> C[Configurações]
```
Regras de UX: nada de digitação em movimento (ações de execução em botões grandes, uso com uma mão parado); contraste
para sol forte; modo claro/escuro; durações sempre com o rótulo "estimativa sem trânsito" (vem da API em
`disclaimers`); economia física (km/tempo) separada da melhoria de pontuação.

## 3. Arquitetura Flutter (ADR-0006)
| Camada | Escolha | Observação |
|---|---|---|
| Estado | Riverpod | testável sem `BuildContext` |
| HTTP | Dio + interceptors | auth, `Idempotency-Key`, retry só em idempotentes |
| Cliente da API | gerado de [`docs/api/openapi.json`](../api/openapi.json) | gerador e versões a verificar via Context7 no scaffold |
| Banco local | Drift (SQLite) | rota, paradas, encomendas, eventos pendentes; criptografia (SQLCipher) a avaliar (contém PII) |
| Segredos | flutter_secure_storage | refresh token no Keystore/Keychain |
| Mapa | MapLibre | **provedor de tiles pendente** (custo/licença — decisão do PO) |
| Navegação externa | intents Google Maps / Waze | integrações oficiais por URL; sem navegação própria |
| Localização | permissão explícita, só em uso | posição atual para reotimização |

Organização por funcionalidade (`auth`, `routes`, `imports`, `optimization`, `execution`, `vehicles`, `settings`,
`sync`), cada uma com `data` (API + Drift), `domain` (modelos) e `ui`.

## 4. Autenticação e sessão (backend já pronto)
- `POST /auth/register` → `POST /auth/login {email, password, deviceLabel}` → `{accessToken (15 min), refreshToken}`.
- `POST /auth/refresh` troca o refresh a cada uso; reuso de refresh antigo revoga a família (o app volta ao login).
- `POST /auth/logout` (sessão) e `/auth/logout-all`. 401 ⇒ tentar um refresh; falhou ⇒ login.
- Nunca logar tokens; refresh só no armazenamento seguro.

## 5. Estados assíncronos e erros (backend já pronto)
- Geocodificação: após `POST /imports`, consultar `GET /imports/{id}` até nenhuma linha `PENDING`/`PROCESSING`
  (backoff 1→5 s). Estados por linha e ações: `NEEDS_REVIEW`/`AMBIGUOUS` → escolher candidato; `NOT_FOUND` → corrigir
  texto ou pino; `OUT_OF_COVERAGE` → ignorar ou pino (validado); grupos `NEEDS_CONFIRMATION` → confirmar/separar.
- Otimização: `POST` → 202 + `Location` + `Retry-After`; consultar até `SUCCEEDED|FAILED|CANCELLED|STALE`. `STALE` ⇒
  oferecer refazer. `CONSTRAINT_DECISION_REQUIRED` ⇒ tela de decisão por restrição (cada aprovação leva `routeRevision`).
- Erros RFC 9457 com `code` estável (`docs/api/API_CONTRACTS.md`); 429/503 respeitam `Retry-After`.

## 6. Offline e sincronização (a construir na Fase 3)
- Rota aplicada é baixada inteira (paradas na ordem da versão, encomendas, entradas, pontos).
- Transições de encomenda feitas sem rede vão para uma fila local com `Idempotency-Key` (8–100 caracteres) e
  `deviceTime`; reenvio é seguro: o backend devolve o resultado original (`replayed: true`) e recusa chave reusada com
  conteúdo diferente (409).
- Conflitos: o servidor é a fonte da verdade para a tabela de transições (409 `INVALID_TRANSITION` ⇒ marcar evento como
  rejeitado e mostrar ao usuário); a revisão da rota (`revision`) indica que a ordem mudou em outro lugar.
- Endpoint de lote `/sync` previsto no contrato, **não implementado** (Fase 3). Mapas e navegação offline completos
  **não** são prometidos.

## 7. Fixtures de desenvolvimento
`scripts/dev-fixtures.sh` (com o backend rodando localmente): cria um usuário de teste, uma rota e importa 10 endereços
REAIS da base pública do CNEFE (Pinheiros), sem dado de destinatário. Para fluxos sem a base CNEFE, os testes do backend
usam ruas fictícias (`CnefeGeocoderIT.loadFixtures`).

## 8. Testes do app
Unitários (domínio, fila de sync), widget e golden (contraste/tema), integração em emulador Android e simulador iOS
contra o backend local, e testes de interrupção de rede (modo avião durante a execução).

## 9. Ferramentas e MCPs úteis (investigação)
| Ferramenta | Para quê | Situação |
|---|---|---|
| Flutter/Dart SDK | o app | **não instalado** (auditoria da Fase 0); instalar a estável vigente no scaffold |
| Android SDK + emulador | testes Android | presente (Fase 0) |
| Simulador iOS (ferramenta disponível nesta sessão) | testes iOS e screenshots | disponível; exige build iOS |
| REA (`inspect_adb_*`, `capture_adb_screen`, `read_adb_logcat`) | inspecionar app/emulador Android, auditar APK (chaves embutidas) | disponível |
| Context7 | documentação atual de Flutter, Riverpod, Dio, Drift, MapLibre | disponível |
| Figma MCP | implementar telas fiéis ao design | exige autorização e um arquivo de design |
| MCP do SDK do Dart | análise/execução de testes pelo agente | a verificar na versão instalada |

## 10. Marcos sugeridos (cada um com testes e handoff)
| Ciclo | Entrega |
|---|---|
| 3.1 | Scaffold, design system mínimo, auth com refresh, cliente gerado |
| 3.2 | Nova rota + revisão de endereços (candidatos, pino, grupos) |
| 3.3 | Otimização assíncrona + proposta no mapa + aplicar |
| 3.4 | Execução offline (Drift + fila com idempotência) + navegação externa |
| 3.5 | Reotimização no expediente + decisões de restrição |
| 3.6 | Veículos, configurações, testes de campo internos |

## 11. Riscos e decisões pendentes
- Provedor de tiles do mapa (custo e licença) — decisão do PO.
- Criptografia do banco local (PII) — SQLCipher a avaliar.
- Contas nas lojas (Play/App Store) e política de dados — PO.
- Bateria/dados móveis — medir no beta.
- Licença comercial do CNEFE continua bloqueando produção (não o desenvolvimento do app).
