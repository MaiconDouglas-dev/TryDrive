# Requisitos LGPD — para avaliação jurídica antes do lançamento

_Não é parecer jurídico. Lista de questões que um(a) advogado(a) deve validar. 2026-12-12._

## Papéis (a definir juridicamente)
- Entregador ↔ plataforma: provavelmente **controlador** dos próprios dados → base legal: execução de contrato.
- Dados de **destinatários** inseridos pelo entregador: a empresa atua como **operadora** do entregador?
  Ou o entregador é controlador "doméstico"? A resposta muda contratos, termos e responsabilidade.

## Requisitos de produto já incorporados (Privacy by Design)
1. Minimização: nome/telefone de destinatário **opcionais**; endereço é o mínimo necessário.
   O telefone fica só no aparelho, por um dia (ADR-0013). **Avaliar juridicamente:** base legal para o contato e a entrega do
   número ao WhatsApp.
2. Retenção: anonimização automática de dados de destinatário após N dias (padrão sugerido 30, configurável).
   **Desde o ciclo 4** `import_line` guarda endereços colados (texto e campos). **Mecanismo de expurgo pronto e
   DESLIGADO** (CTO REVIEW 002, item 6): `di.imports.retention.enabled` (padrão `false`), `uncommitted` (proposta 7 dias),
   `committed` (proposta 30 dias), `cron`. Ligar só depois da aprovação do PO e parecer jurídico. Limite de 20 lotes
   abertos por usuário já ativo.
3. Isolamento: dados nunca compartilhados entre usuários no MVP (memória de endereços privada).
4. Exclusão de conta e dados pelo titular; exportação dos dados do entregador (portabilidade).
5. Logs sem PII; criptografia em trânsito (TLS) e de campos sensíveis em repouso.
6. Localização: consentimento explícito, finalidade clara, coleta só durante uso.
7. Sem envio de PII a IA generativa sem base legal, finalidade e proteção.
8. Subprocessadores (geocoding, tiles, hospedagem, e-mail) listados na política de privacidade; verificar
   transferência internacional (art. 33).

## Pendências jurídicas
- Política de privacidade e termos de uso.
- Base legal para dados de destinatários e para Address Intelligence colaborativa (futuro).
- RIPD/DPIA para localização e dados de terceiros.
- Encarregado (DPO) — necessidade para porte da empresa (verificar regulamento da ANPD para agentes de pequeno porte).
- Prazos e procedimento de comunicação de incidentes.
- Contratos/DPAs com fornecedores.
