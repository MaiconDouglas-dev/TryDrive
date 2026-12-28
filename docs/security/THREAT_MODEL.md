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

## 7. Ciclo 3.1.4 — conta, sessões e privacidade (CTO REVIEW 010, ADR-0010)
| Ameaça | Controle | Evidência |
|---|---|---|
| Access token roubado continua valendo após logout/troca de senha/exclusão | claim `sid` + validação da sessão e do status da conta a cada requisição | `AccountIT.logout…Immediately`, `logoutAll…`, `PasswordResetIT`, `tokenWithoutSessionClaimIsRejected` |
| Encerrar sessão de outro usuário (BOLA) | busca por `(id, user_id)`; alheia ou inexistente = 404; a sessão da vítima segue ativa | `AccountIT.anotherAccountsSessionIsNotFound…`, `ApiSecuritySweepIT` |
| Celular desbloqueado nas mãos de outra pessoa: exportar, excluir, vincular | identidade confirmada há ≤ 5 min (senha ou provedor vinculado); tentativas de senha limitadas por conta | `AccountIT.sensitiveOperationsRequireRecentAuthentication`, `deletionRequires…` |
| Tomada de conta por e-mail igual no provedor | vínculo só com sessão ativa + token novo; identidade de outra conta = 409 `IDENTITY_IN_USE` | `AccountIT.linksAndUnlinks…` |
| Ficar sem como entrar | último método não pode ser removido (409 `LAST_SIGN_IN_METHOD`) | `AccountIT.theLastSignInMethodCannotBeRemoved` |
| Exportação vazar segredos ou dados de terceiros | SPI por módulo com campos escolhidos; destinatários só como contagem; `no-store` | `AccountIT.exportHasTheHoldersData…` |
| Exclusão parcial deixa dados | remoção por cascata em uma transação; recibo sem e-mail; job repete falhas | `AccountIT.deletionRemovesEveryRow…`, `AccountDeletionGraceIT` |
| Sessão reaparece no aparelho após logout com falha no Keychain/Keystore | registro "saiu" + marca em armazenamento comum bloqueiam a restauração; limpeza concluída no próximo início | `logout_persistence_test.dart` |

Custo: +1 consulta por PK por requisição autenticada (ADR-0010). Pendências: rate limit de `/account/*` por IP
herdado do limite global; medir o custo do validador em carga antes do beta.

## 8. Ciclo 3.2.2 — câmera e leitura de etiqueta (CTO REVIEW 012)

| Ameaça | Controle |
|---|---|
| Foto da etiqueta (nome, CPF, telefone de terceiros) vazar ou persistir | OCR só no aparelho; a foto vai para o cache do app e é apagada no `finally`; resíduos (`CAP*`) limpos ao iniciar o app e a cada abertura da leitura; nada na galeria |
| Texto bruto da etiqueta em logs, telemetria ou servidor | texto bruto não é guardado nem registrado; só campos de entrega entram no rascunho, e só vão ao servidor em "Verificar endereços" |
| Permissões além do necessário | só `CAMERA` (pedida após o toque); microfone e armazenamento externo herdados do plugin removidos do manifesto; sem localização |
| Nome de pessoa enviado dentro de um campo de endereço | "A/C", "Recebedor", observações e afins descartados; documento, telefone e e-mail saem de qualquer ponto da linha. Trecho sem palavra de bairro reconhecida fica fora até a pessoa dizer o que é. Um nome que comece com palavra de bairro ("Santa…") ainda pode passar: conferência obrigatória |
| Endereço do remetente usado como destino (erro silencioso) | parser não escolhe entre dois endereços plausíveis; ordem de leitura duvidosa derruba a marcação; conferência obrigatória antes de adicionar |
| Resultado de outra conta ou leitura atrasada | sequência por leitura e geração da sessão; troca de conta descarta a leitura e volta à Home |

### 8.1 Leitura contínua (ciclo 3.2.3, CTO REVIEW 013)

| Ameaça | Controle |
|---|---|
| Nome junto do complemento rotulado ("Complemento: apto 8 Fulano") | só o formato conhecido entra; a sobra exige decisão, fica fora do formulário ao editar e nunca vira bairro sozinha |
| Leituras de uma conta passarem para outra | sessão em memória ligada à geração da sessão; formulário, pergunta de saída e OCR em andamento também são encerrados |
| Foto pendente aceita sem a pessoa ver | só o toque em "Adicionar" aceita; revisar ou sair avisa que a etiqueta na tela fica de fora |
| Leitura nova apagar correção pendente ou confirmação incerta | a câmera não abre e o rascunho recusa a inclusão até a pendência ser resolvida na conferência |
| Lote já gravado numa rota virar lista nova e duplicar entregas (CTO REVIEW 013-R1) | na dúvida, lote, linhas e destino ficam bloqueados no controlador e nas telas; só a recuperação da mesma tentativa libera, depois de o servidor encerrar a versão revisada; `GET` aberto, falta de rede, 404, 409 e 503 não liberam. A confirmação leva a versão revisada, então pedido atrasado ou lista mudada em outro aparelho é recusado (ADR-0011, `LateCommitIT`, `CommitRecoveryIT`). A tentativa é gravada antes do envio e sobrevive ao fechamento do app (US-1220, `restart_regression_test`). Registro ilegível e resposta incoerente não liberam novo envio. Resta: dois lotes independentes, e app desinstalado durante a dúvida |
| Recuperação usada para encerrar ou revelar lote de outra conta | busca e trava por id e usuário do token: 404 sem alterar nada (`ApiSecuritySweepIT`, `CommitRecoveryIT`). A chave da tentativa vencedora não aparece na resposta nem nos logs |
| Decisão gravada se perder ao editar durante uma falha de rede (CTO REVIEW 014-A-R1) | condição única `draftLocked` no controlador e nas telas; só a consulta ao mesmo lote ou o descarte com aviso liberam |
| Encomendas juntadas ou local escolhido sem a pessoa perceber (CTO REVIEW 014-A) | nada pré-escolhido; o painel mostra todas as encomendas do grupo, mesmo com filtro; grupo que mudou interrompe a sequência; resposta perdida só vale com prova no mesmo lote |
| Chave do mapa vazar (014-B.2) | fora do Git e recusada fora de `dev`; vai no cabeçalho, nunca na URL, e só para a origem exata do provedor (filtro no SDK antes do estilo, sem seguir redirecionamento no cliente HTTP; provado com dois destinos em Android e iOS, 014-B.2-R1); ausente dos logs do app, do servidor e do iOS. No aparelho é extraível: antes de distribuir o app, usar chave própria, com limite de consumo |
| Provedor do mapa conhecer a entrega (014-B.2) | mapa só carrega ao abrir o ajuste; o provedor recebe IP e região, nunca endereço, lote ou sessão. **Risco residual:** a região é a vizinhança da entrega, e o número do bloco aparece no log do aparelho |
| Ponto gravado sem a pessoa ver (014-B.2) | só vale toque em área desenhada e de perto; perda do mapa ou qualquer novo toque desfaz a escolha na hora, e o ponto só vale com o pino aplicado; o centro nunca é escolha |

## 9. Telefone do cliente e aviso pelo WhatsApp (ADR-0013)

| Ameaça | Controle |
|---|---|
| Telefone vazar pelo servidor, exportação ou log | nunca é enviado nem registrado; erro ao abrir o WhatsApp é tratado sem registrar o endereço, que contém o número |
| Telefone ficar no aparelho depois do uso, ou passar a outra conta | armazenamento seguro, um registro por conta e dia; apagado ao sair, ao excluir a conta e na virada do dia |
| Número parar no navegador ou no histórico | só o esquema `whatsapp:`; sem o aplicativo, o app avisa e não abre nada |
| Mensagem para o cliente errado | número por encomenda; com várias na parada, a pessoa escolhe; ela confere e envia no WhatsApp |
| Outro aplicativo registrar o esquema `whatsapp:` | risco residual do sistema: receberia o número e a mensagem, sem endereço |
