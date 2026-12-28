# ADR-0013 — Telefone do cliente só no aparelho, para avisar pelo WhatsApp

- **Status:** **Proposta** — pedida pelo PO em 2026-12-28 e implementada em branch; falta a revisão do CTO e a avaliação
  jurídica.
- **Data:** 2026-12-28
- **Origem:** pedido do PO: avisar o cliente de que a entrega está próxima, para diminuir a espera do entregador
- **Evidência:** `whatsapp_test.dart`, `route_screen_test.dart`

## Contexto

`PRIVACY_BY_DESIGN.md` §6 dizia para não pedir telefone no MVP. O pedido do PO muda essa regra. O telefone é dado de uma pessoa
que não usa o app, e o orçamento é US$ 0.

## Decisão

1. O telefone é **opcional, digitado pelo entregador** ao tocar em "Avisar no WhatsApp", por encomenda.
2. **Nunca vai para o servidor.** Fica no armazenamento seguro do aparelho (Keychain ou Keystore), num registro de uma conta e
   um dia.
3. O registro é apagado ao sair da conta, ao excluir a conta e quando o dia muda (com o app aberto, ou na próxima abertura). De
   outra conta, de outro dia ou ilegível, é apagado ao ser lido. Reabrir a mesma rota no mesmo dia o reaproveita.
4. O app abre o WhatsApp com a mensagem pronta, sem endereço. **A pessoa confere e envia.** Usa `whatsapp://send`: com
   `https://wa.me`, sem o aplicativo instalado, o número iria parar no navegador.
5. A leitura de etiqueta continua descartando telefone.

## Consequências

- Nada muda na API, no banco, na exportação ou na retenção do servidor.
- O telefone não acompanha a conta em outro aparelho.
- Se o app não for aberto no dia seguinte, o registro cifrado fica no aparelho até a próxima abertura.
- Ao abrir a conversa, número e mensagem passam ao WhatsApp, que tem as próprias regras. A tela de Privacidade diz isso.
- O uso comercial de um WhatsApp pessoal pelo entregador depende dos termos do WhatsApp; não foi avaliado.

## Alternativas

- **Envio automático** (WhatsApp Business Platform): serviço pago, com cadastro da empresa, modelos aprovados e consentimento do
  cliente; exigiria enviar o telefone ao servidor. Fica para decisão própria.
- **Ler o telefone da etiqueta:** pouparia digitação, mas passa a coletar dado de quem não o forneceu ao entregador. Só com
  decisão do CTO e do PO.
