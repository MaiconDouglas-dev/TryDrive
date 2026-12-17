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
| Não pedir câmera nem localização na abertura; pedir só no momento do uso, explicando o motivo | ✅ o app atual não pede nenhuma permissão; teste garante que a abertura não chama a rede |
| Sempre oferecer alternativa manual (digitar endereço, escolher ponto no mapa) | regra para 3.2.x/3.3 |
| Sem tokens, endereços, documentos ou imagens de etiqueta nos logs | ✅ `AppLogger` (só método, caminho sem query, status, duração); backend com máscara de PII (ciclo 7) |
| OCR no aparelho primeiro; foto de etiqueta não é guardada por padrão | regra para 3.2.2/3.2.3 |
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
| Coordenadas e correções de pino | geocodificador / entregador | parar no lugar certo | backend (memória privada por usuário) | essencial | nenhum | proposta: 12 meses sem uso ⇒ apagar |
| Localização atual | aparelho (com permissão, só em rota) | reotimizar a partir de onde o entregador está | enviada só no pedido de reotimização | essencial à função | nenhum | não armazenada como histórico no MVP |
| Foto de etiqueta | câmera (3.2.2) | extrair texto | só na memória do aparelho | transitória | nenhum (OCR local) | descartada após a leitura |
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

## 4. Exclusão e exportação
- Exclusão de conta: apagar perfil, veículos, rotas, lotes, memórias e sessões; revogar todos os refresh tokens.
  Backend já revoga todas as sessões (`/auth/logout-all`); a exclusão completa é tarefa do ciclo 3.1.4 + backend.
- Exportação: rotas e endereços em formato legível (CSV/JSON) — a especificar no 3.1.4.
- Logout no aparelho: apaga tokens do armazenamento seguro **antes** de qualquer rede (✅ 3.1.2) e, a partir do 3.4,
  o banco local criptografado.

## 5. Fluxo de atendimento ao titular (proposta)
Pedido pelo app (Configurações → Privacidade, 3.1.4) ou e-mail do encarregado → confirmação de identidade pela própria
sessão → execução automatizada (exportar/apagar) → registro mínimo do atendimento sem conteúdo dos dados. Prazo e canal
definidos pelo jurídico.

## 6. Destinatários das entregas
São titulares que não usam o app. O entregador informa endereço (e, no futuro, nome da etiqueta). Minimizar: não pedir
nome nem telefone no MVP; o OCR extrai só endereço e identificador da encomenda; nada vai para serviços de IA.

## 7. Pontos que exigem avaliação jurídica
Base legal para endereços de destinatários; papéis (controlador/operador) entre entregador, plataforma de origem e
TryDrive; prazos de retenção da §3; termos de uso e política de privacidade; encarregado (DPO); transferência
internacional (se houver nuvem fora do Brasil); licença comercial do CNEFE (bloqueia produção).
