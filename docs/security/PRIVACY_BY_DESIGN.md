# Privacy by Design — requisitos técnicos

_Criado no ciclo 3.1.2 (CTO REVIEW 008, 2026-12-17). Documento técnico, **não é parecer jurídico** e não declara
conformidade com a LGPD: os pontos jurídicos estão em `LGPD_REQUIREMENTS.md` e §7 abaixo. Requisito permanente do
projeto (também em `CLAUDE.md`)._

## 1. Princípios (permanentes)
Privacy by Design e by Default · minimização · limitação de finalidade · retenção controlada · segurança no
armazenamento e no transporte · isolamento entre usuários · transparência.

## 2. Regras de produto (app e backend)
| Regra | Situação |
|---|---|
| Não pedir câmera nem localização na abertura; pedir só no momento do uso, explicando o motivo | ✅ a câmera, única permissão do app, é pedida só ao tocar em "Ler etiqueta"; localização não é usada; Ajustes e Privacidade explicam, e um teste compara o texto com as permissões declaradas |
| Sempre oferecer alternativa manual (digitar endereço, escolher ponto no mapa) | regra para 3.2.x/3.3 |
| Sem tokens, endereços, documentos ou imagens de etiqueta nos logs | ✅ `AppLogger` (só método, caminho sem query, status, duração); backend com máscara de PII (ciclo 7) |
| OCR no aparelho primeiro; foto de etiqueta não é guardada por padrão | ✅ na leitura de uma etiqueta (3.2.2) e na sequência (3.2.3) |
| Não coletar CPF de destinatário | ✅ nenhum campo de CPF no modelo |
| Sem dados pessoais desnecessários | ✅ destinatário só como endereço + identificador da encomenda |
| Sem analytics de terceiros sem aprovação do PO | ✅ nenhum SDK de analytics |
| Sem dados reais em dev/test | ✅ fixtures sintéticas |

## 3. Inventário preliminar de dados
| Dado | Origem | Finalidade | Onde fica | Necessidade | Terceiros | Retenção proposta (PO/jurídico) |
|---|---|---|---|---|---|---|
| E-mail e hash da senha (Argon2) | entregador | conta e login | backend | essencial | nenhum | enquanto a conta existir |
| Identidade Google/Apple: `sub` do provedor, indicação de e-mail privado da Apple (3.1.3) | provedor, só com o toque do entregador | entrar sem senha | backend (`external_identity`) | só para quem escolhe o login social | Google/Apple recebem o pedido de login do próprio entregador; o TryDrive não envia dados a eles | enquanto a conta existir |
| ID token e nonce do login social | provedor / backend | validar a identidade e impedir repetição | backend guarda **só o hash**, até o token vencer (≤ 1 h) | essencial ao login social | nenhum | apagados pela rotina diária |
| Token de redefinição de senha | backend | recuperar acesso | e-mail do entregador; backend guarda **só o hash** | essencial | provedor de e-mail transacional (a contratar; hoje só arquivo local em dev) | 30 min de validade; apagado 1 dia depois |
| Tokens de sessão | backend | manter sessão | Keychain/Keystore do aparelho; refresh com hash no backend | essencial | nenhum | access 15 min; refresh 30 dias, rotativo, revogado no logout |
| Perfil e veículos (consumo, combustível, preço) | entregador | custo por km | backend | essencial ao valor do produto | nenhum | enquanto a conta existir |
| Endereços de entrega e identificadores de encomenda | entregador (digitação, colagem, CSV; OCR no 3.2) | montar e otimizar rotas | backend; no aparelho (offline, 3.4, criptografado) | essencial | OSRM e geocodificador são **próprios** (sem envio a terceiros) | proposta: 90 dias após a rota; lotes de importação já têm retenção configurável (`ImportRetentionJob`) |
| Tentativa de confirmação sem resultado (US-1220): identificadores da conta, da chave, do lote e da rota, versão, política e hora | app | não duplicar entregas depois de fechar o app | armazenamento comum do app, só no aparelho; sem endereço nem token | essencial à função | nenhum | até o resultado ou o descarte; 30 dias (proposta), apagada quando a mesma conta abre o app; se ela não voltar a abrir, ou se o registro for ilegível, fica até o descarte ou a desinstalação |
| Coordenadas e correções de pino | geocodificador / entregador | parar no lugar certo | backend (memória privada por usuário) | essencial | nenhum | proposta: 12 meses sem uso ⇒ apagar |
| Região vista no mapa do ajuste (014-B.2; hoje só em desenvolvimento, com dados de teste) | app, quando a pessoa abre "Ajustar no mapa" | desenhar o mapa | não é guardada pelo TryDrive | essencial à função; há a correção pelo texto | Stadia Maps recebe IP e região (vizinhança da entrega); nunca endereço, nome ou lote | conforme o provedor; avaliar base legal e transferência internacional antes do piloto |
| Localização atual | aparelho (com permissão, só em rota) | reotimizar a partir de onde o entregador está | enviada só no pedido de reotimização | essencial à função | nenhum | não armazenada como histórico no MVP |
| Foto de etiqueta | câmera (3.2.2 e 3.2.3) | extrair texto | arquivo temporário do app, só no aparelho | transitória | nenhum (OCR local) | descartada após a leitura |
| Eventos de entrega (entregue/falhou, motivo) | entregador | execução e histórico | backend | essencial | nenhum | junto com a rota |
| Logs técnicos | app/backend | diagnóstico | backend/aparelho (debug) | necessária | nenhum hoje | proposta: 30 dias |

### 3.1 Login social (3.1.3) — o que muda
- O app pede ao Google só e-mail/perfil básico e à Apple só o e-mail (sem nome). Apple pode entregar e-mail privado
  (`@privaterelay.appleid.com`): é aceito e marcado; não pedimos o e-mail real.
- Nada de Firebase nem SDK de analytics. O ID token sai do aparelho só para o nosso backend, que confere assinatura,
  emissor, audiência e validade, e guarda apenas o hash para impedir repetição.
- E-mail igual não vincula contas sozinho (evita tomar a conta de outra pessoa): vincular exigirá provar a posse da
  conta existente (3.1.4).
- **Requisitos futuros registrados:** excluir conta apaga também `external_identity`; desvincular um provedor; ao
  excluir conta criada com Apple, revogar o token na Apple (`/auth/revoke`, exigência da App Store); informar na
  política de privacidade o uso de Google/Apple como meio de login.

## 4. Exclusão e exportação (✅ ciclo 3.1.4 — ADR-0010)
- **Exclusão de conta** (Ajustes → Excluir conta): consequências → digitar EXCLUIR → confirmar → identidade recente →
  acesso bloqueado e todas as sessões revogadas na hora → remoção física de tudo que pertence à conta → limpeza do
  aparelho → resultado real na tela (`COMPLETED`, ou `PENDING` se houver carência — nunca diz "apagado" antes).

  | Categoria (tabela) | Tratamento | Por quê |
  |---|---|---|
  | `app_user`, `user_profile`, `vehicle`, `subscription` | **apagados** (cascata a partir de `app_user`) | dados do titular |
  | `route`, `stop`, `parcel`, `route_version(_stop)`, `delivery_event`, `optimization_run` | **apagados** | operação do titular; contêm dados de destinatários |
  | `import_batch`, `import_line`, `import_line_candidate`, `address_memory` | **apagados** | texto colado e endereços (terceiros) |
  | `auth_session`, `refresh_token`, `password_reset_token`, `external_identity` | **apagados** (revogados antes) | credenciais e vínculos |
  | `federated_nonce`, `federated_token_use` | sem dado do titular; expiram sozinhos | anti-replay |
  | `account_deletion` | **retido** (id aleatório da conta, datas, status, resultado da Apple; sem e-mail, sem FK) | comprovar o atendimento ao pedido; prazo de guarda = decisão jurídica |
  | Logs da aplicação | não contêm e-mail/endereço (`LogPrivacyIT`); podem conter o id da conta até expirarem | política de retenção de logs pendente |
  | Backups do banco | contêm a conta até o backup expirar | política de backup pendente (não há backup de produção ainda) |

  Carência (`di.identity.account-deletion.grace`): padrão técnico **0** (remoção imediata). Se o PO/jurídico definir
  carência, a conta fica bloqueada e a resposta é `PENDING`, e o job (`purge-interval`, 5 min) remove no prazo;
  falhas de remoção são repetidas pelo mesmo job (idempotente, transacional, isolado por conta).
  Apple: revogação no servidor via `authorizationCode` novo (TN3194), sem guardar token; sem chave `.p8`, o app explica
  a revogação manual. A exclusão nunca é bloqueada por isso.
- **Exportação** (Ajustes → Exportar meus dados): JSON gerado na hora (nada guardado no servidor), entregue pela folha
  de compartilhamento do sistema (o share_plus grava uma cópia temporária no cache do app só para a entrega). Inclui
  conta, perfil, veículos, plano, rotas (com contagens) e metadados de importações. **Não inclui** senha/hash, tokens,
  credenciais de provedor nem conteúdo de destinatários (só contagens) — exportar dados de terceiros depende de
  avaliação jurídica (§7). Exige identidade confirmada há ≤ 5 min.
- Logout no aparelho: além do que a linha seguinte apaga, mantém só a tentativa de confirmação sem resultado, que volta apenas para a mesma conta (US-1220).
- Logout no aparelho: apaga tokens do armazenamento seguro **antes** de qualquer rede (✅ 3.1.2) e, a partir do 3.4,
  o banco local criptografado.

## 5. Fluxo de atendimento ao titular (proposta)
Implementado no app (3.1.4): Ajustes → Privacidade explica dados e finalidades em linguagem simples, sem citar base
legal nem afirmar conformidade com a LGPD. Pedido pelo app (Ajustes → Privacidade) ou e-mail do encarregado → confirmação de identidade pela própria
sessão → execução automatizada (exportar/apagar) → registro mínimo do atendimento sem conteúdo dos dados. Prazo e canal
definidos pelo jurídico.

## 6. Destinatários das entregas
São titulares que não usam o app. O entregador informa endereço (e, no futuro, nome da etiqueta). Minimizar: não pedir
nome no MVP; o telefone é opcional, digitado para avisar pelo WhatsApp, fica só no aparelho e é apagado no dia seguinte ou ao
sair da conta (ADR-0013, pedido do PO em 28/12/2026); o OCR extrai só endereço e identificador da encomenda; nada vai para serviços de IA.

## 7. Pontos que exigem avaliação jurídica
Base legal para endereços de destinatários; papéis (controlador/operador) entre entregador, plataforma de origem e
TryDrive; prazos de retenção da §3; termos de uso e política de privacidade; encarregado (DPO); transferência
internacional (se houver nuvem fora do Brasil); licença comercial do CNEFE (bloqueia produção).
Novos no 3.1.4: carência da exclusão (hoje 0); prazo de guarda do recibo `account_deletion`; retenção de logs e
backups com o id da conta excluída; incluir ou não, na exportação, dados de destinatários e eventos de entrega com
posição; textos legais (termos, política) para os links de Ajustes → Sobre (ocultos até existirem).
