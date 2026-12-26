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
| Cliente da API | gerado de [`docs/api/openapi.json`](../api/openapi.json) por **swagger_parser 2.4.0** (`http_client: dio`, `serializer: plain`, enums desconhecidos preservados) | ✅ 3.1.1 — Dart puro, sem build_runner; `apps/mobile/tool/generate_api.sh`; CI confere |
| Banco local | Drift (SQLite) | entra no 3.4 (execução offline); decisões de criptografia em §6.1 |
| Segredos | flutter_secure_storage | refresh token no Keystore/Keychain |
| Mapa | MapLibre | **provedor de tiles pendente** (custo/licença — decisão do PO) |
| Navegação externa | intents Google Maps / Waze | integrações oficiais por URL; sem navegação própria |
| Localização | permissão explícita, só em uso | posição atual para reotimização |

Organização por funcionalidade (`auth`, `routes`, `imports`, `optimization`, `execution`, `vehicles`, `settings`,
`sync`), cada uma com `data` (API + Drift), `domain` (modelos) e `ui`. No 3.1.1 só existem `core/` (config, api,
network, session, logging) e `features/diagnostics` (tela técnica temporária); as demais pastas nascem com a
funcionalidade, sem estruturas vazias. Versões e estrutura: `apps/mobile/README.md`.

## 4. Autenticação e sessão (backend já pronto)
- `POST /auth/register` → `POST /auth/login {email, password, deviceLabel}` → `{accessToken (15 min), refreshToken}`.
- `POST /auth/refresh` troca o refresh a cada uso; reuso de refresh antigo revoga a família (o app volta ao login).
- `POST /auth/logout` (sessão) e `/auth/logout-all`. 401 ⇒ tentar um refresh; falhou ⇒ login.
- Nunca logar tokens; refresh só no armazenamento seguro.

**Regras técnicas implementadas no 3.1.1** (`apps/mobile/lib/core`, com testes):

| Regra | Como |
|---|---|
| Armazenamento dos tokens | `SecureTokenStore`: Keychain (`first_unlock_this_device`, não migra para outro aparelho) e Keystore (RSA OAEP + AES-GCM); Android com `allowBackup=false` e `data_extraction_rules` excluindo tudo |
| Refresh rotativo | cada refresh grava o par novo; reuso do antigo é recusado pelo servidor (teste real) |
| Um refresh por sessão | `AuthInterceptor`: N 401 simultâneos compartilham um único refresh; quem já tem o token novo só repete |
| Múltiplos 401 / laço | cada requisição é repetida no máximo 1 vez; operação pública (`openapi.security: []`) nunca dispara refresh |
| Encerramento de sessão | refresh rejeitado (400/401) apaga os tokens e sinaliza `sessionExpiredProvider`; sem rede no refresh, a sessão fica |
| Logout e limpeza | `TokenStore.clear()`; no 3.4 também apaga o banco local (ver §6.1) |
| Isolamento | um único `TokenStore`; trocar de conta = logout + limpeza; nenhum dado de outro usuário fica em memória/disco |
| Sem tokens em log | `AppLogger` mascara Bearer/JWT e chaves sensíveis; log HTTP só com método, caminho sem query, status e tempo; nada em release |
| Dados de destinatários | endereço, texto colado e coordenadas são chaves mascaradas; a UI nunca mostra `detail` cru do servidor |
| Timeouts e retries | conexão 10 s, envio/recebimento 20 s; até 2 repetições (0,5 s, 1 s) só em GET/HEAD ou com `Idempotency-Key` (menos a confirmação do lote, de envio único, ADR-0011), em falha de rede/timeout/503 com `Retry-After` ≤ 5 s; 429 e 4xx nunca |
| Idempotência | `newIdempotencyKey()` (128 bits); uma chave por ação do usuário, reutilizada em todas as tentativas |
| Transporte | `AppConfig` exige HTTPS em staging/prod; HTTP só em dev e só para host local; Android libera HTTP só no build de debug |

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

### 6.1 Armazenamento offline criptografado — decisões para o ciclo 3.4 (não implementado)
O banco local terá PII de destinatários (endereço, complemento, nome do ponto). Decisões a fechar antes de codar:

| Tema | Proposta | Quem decide |
|---|---|---|
| Criptografia em repouso | Drift sobre SQLCipher (`sqlite3` com SQLCipher); chave aleatória de 256 bits gerada no 1º uso e guardada no `flutter_secure_storage`; sem chave derivada de senha | CTO (técnico) |
| Proteção do arquivo | Android: armazenamento interno + backup desligado (já feito); iOS: `NSFileProtectionCompleteUntilFirstUserAuthentication` | CTO |
| O que guardar | só a rota em execução e as pendentes de envio; nada de histórico antigo no aparelho | PO |
| Retenção local | apagar a rota N dias após concluída e tudo no logout ou troca de conta | PO (N) |
| Chave perdida (reinstalação/restauração) | banco descartado e baixado de novo; eventos não enviados são o único risco → avisar antes do logout | CTO |
| Desempenho | medir custo do SQLCipher com 200 paradas em aparelho de entrada antes de fixar | engenharia (3.4) |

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

## 10. Marcos (reorganizados pelo PO em 2026-12-17; fonte: `docs/ROADMAP.md`)
| Ciclo | Entrega |
|---|---|
| 3.1.1 ✅ | Fundação: config por ambiente, Dio, sessão com refresh único, erros, log seguro, pt-BR, cliente gerado, CI |
| 3.1.2 ✅ | Design system (`DESIGN_SYSTEM.md`), splash nativa, estados de sessão, go_router, correções de sessão |
| 3.1.3 ✅ | Auth: cadastro, login, recuperação, Apple e Google |
| 3.1.4 ✅ | Configurações, segurança e privacidade |
| 3.2.1 ✅ (revisão do CTO pendente) | Home do dia e entrada de endereços (`features/routes`, `features/address_entry`; rascunho só em memória; sem mapa nem otimização) |
| 3.2.2–3.2.4 | Câmera e OCR · leitura contínua · revisão das paradas |
| 3.3 | Mapas e otimização |
| 3.4 | Execução, navegação externa e offline (Drift + fila idempotente) |
| 3.5 | Reotimização |
| 3.6 / 3.7 | Performance e acessibilidade · auditoria de segurança e privacidade |

### 10.1 Abertura e navegação (implementado no 3.1.2)
- `AppSession` decide a navegação: `initializing → unauthenticated | authenticated | failed`; `expired` quando o servidor
  recusa a renovação. A abertura só lê o armazenamento seguro (nenhuma rede). "Sem conexão" é tratado por tela.
- Restaurar a última rota em andamento (3.4): virá do banco local; o estado `authenticated` é o ponto de entrada
  (sem persistência fictícia agora).
- `go_router` 18.2.1: `redirectFor` é uma função pura testada para todo estado × caminho (sem laço); `go` no logout
  limpa o histórico; rotas `/dev/*` só existem em dev e fora de release; deep links futuros usam `AppRoutes`.

### 10.2 Autenticação no app (implementado no 3.1.3)
- Telas em `features/auth/presentation`: entrar, criar conta, esqueci a senha, nova senha. Chamadas pelo cliente gerado
  em `features/auth/data/auth_repository.dart`; regras de e-mail/senha iguais às do backend (`credential_rules.dart`),
  com o servidor como autoridade (lista de senhas comuns, `reason` do `WEAK_PASSWORD`).
- **Decisão — login automático depois do cadastro:** o contrato `/register` não devolve tokens; o app chama `/login`
  com as credenciais que o usuário acabou de digitar. Um passo a menos e nenhum contrato novo. Se esse login falhar, a
  conta continua criada e o app vai para "Entrar" com aviso. Não há verificação de e-mail no MVP (decisão anterior).
- **Conta existente:** o servidor responde 409 `EMAIL_UNAVAILABLE` sem dizer se a conta existe; o app sugere entrar ou
  redefinir a senha.
- **Recuperação:** o link do e-mail usa `deliveryintelligence://reset-password?token=…`, mas o esquema próprio **não**
  foi registrado no Android/iOS (outro app poderia capturá-lo). Hoje o usuário cola o código; o link passa a abrir o
  app quando houver domínio para App Links/Universal Links (pendência do PO). A rota `/reset-password?token=` já existe.
- **Apple e Google:** plugins oficiais `google_sign_in` 7.2 e `sign_in_with_apple` 8.2, carregados só no toque. Botões
  só aparecem com `--dart-define=GOOGLE_SERVER_CLIENT_ID=…` e `--dart-define=APPLE_SIGN_IN=true` (Apple só no iOS;
  no Android exigiria fluxo web com Services ID e callback no servidor). O app nunca decide a identidade (ADR-0009).
- Respostas antigas e par de tokens: ver CHANGELOG 3.1.3 (registro único `session.v1`, geração por resposta).

### 10.3 Configuração pendente do login social e do e-mail (PO)
| Item | O que fazer | Onde entra |
|---|---|---|
| Google | Projeto no Google Cloud → tela de consentimento → client IDs **Web**, **Android** (pacote + SHA-1 da assinatura) e **iOS** (bundle ID) | backend: `GOOGLE_OAUTH_CLIENT_IDS` (lista, inclui o Web); app: `GOOGLE_SERVER_CLIENT_ID` (o Web); iOS: `GIDClientID` e URL scheme invertido no `Info.plist` |
| Apple | Conta Apple Developer → App ID com capability *Sign in with Apple* → entitlement no Xcode (`Runner.entitlements`) | backend: `APPLE_CLIENT_IDS` (bundle ID); app: `APPLE_SIGN_IN=true` |
| E-mail | Contratar provedor transacional (SES, Postmark, Resend…) e implementar o adaptador da porta `PasswordResetMailer` | backend: `PASSWORD_RESET_MAIL_ADAPTER`; hoje `dev-outbox` (arquivo em `target/dev-mail`) e `none` em produção (503) |
| Domínio | Domínio próprio para App Links/Universal Links do link de recuperação | `PASSWORD_RESET_LINK_BASE` |

| Apple (revogação, 3.1.4) | Key *Sign in with Apple* (`.p8`), Team ID e Key ID para o servidor gerar o client secret e chamar `/auth/token` + `/auth/revoke` (TN3194). **Adaptador ainda não implementado**: a porta `AppleCredentialRevoker` responde `NOT_CONFIGURED` e o app orienta a revogação manual | backend (segredo só por variável de ambiente / cofre) |

Nenhum segredo vai para o repositório: client IDs são públicos; chaves do provedor de e-mail, só por variável de ambiente.

### 10.4 Ajustes, segurança e privacidade (implementado no 3.1.4)
- **Ajustes** (engrenagem no início provisório): Conta (Minha conta, Métodos de acesso, Segurança e sessões),
  Preferências (Aparência, Aplicativo de navegação, Sons e vibrações), Privacidade (Centro de privacidade, Exportar,
  Excluir conta, Permissões — informativo: nenhuma em uso), Sobre (versão; termos/política ocultos até existirem),
  Desenvolvimento (só `dev`) e Sair da conta.
- **Preferências do aparelho** (`core/preferences`, shared_preferences): tema (sistema/claro/escuro, lido antes do
  primeiro quadro) e vibração (`TdHapticsScope`). Sons: o app ainda não emite, então não há controle.
  **Preferências da conta** (`/me`): nome de exibição e app de navegação (Apple Maps só no iOS). `profile.theme` existe
  no servidor e não é usado pelo app (tema é do aparelho).
- **Identidade recente**: `withRecentAuthentication` repete uma vez a ação depois de pedir a senha (ou o provedor
  vinculado) quando o servidor responde 403 `REAUTHENTICATION_REQUIRED`.
- **Exportação**: share_plus (folha de compartilhamento do sistema; cópia temporária no cache do app). Dependência
  nova justificada: é o único jeito de entregar o arquivo ao usuário nos dois sistemas sem pedir permissão de
  armazenamento.
- **Exclusão**: sai da conta pelo caminho seguro de logout (`endedRemotely`) e mostra o resultado real na tela de
  entrar (excluída ou pendente; revogação manual da Apple quando o servidor não pôde revogar).
- **Logout com falha no armazenamento seguro** (CTO REVIEW 010, 1.1): registro "saiu" + marca em armazenamento comum
  impedem a sessão de reaparecer; a limpeza termina no próximo início; o app avisa quando não pôde garantir.

## 11. Riscos e decisões pendentes
- Provedor de tiles do mapa (custo e licença) — decisão do PO.
- Criptografia do banco local (PII) — proposta em §6.1; retenção local depende do PO.
- iOS: compila e roda no simulador (2026-12-17). ATS ficou no padrão: `http://localhost` já é permitido; nenhuma exceção
  no `Info.plist`. Aparelho físico exige conta Apple Developer e assinatura (PO).
- Contas nas lojas (Play/App Store) e política de dados — PO.
- Bateria/dados móveis — medir no beta.
- Licença comercial do CNEFE continua bloqueando produção (não o desenvolvimento do app).
