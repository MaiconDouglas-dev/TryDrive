# Visão do Produto — Delivery Intelligence (nome provisório)

_Última atualização: 2026-12-12 · Status: rascunho para aprovação do PO_

## Proposta de valor
**Mais entregas. Menos quilômetros. Mais dinheiro no seu bolso.**

Não somos "mais um roteirizador". Somos um **copiloto logístico** para o entregador autônomo:
organiza a carga, ordena as paradas, acompanha o expediente, lembra das particularidades de cada
endereço e mostra quanto ele realmente ganhou por hora e por quilômetro.

## Problema
O entregador autônomo de last-mile (Mercado Livre, Shopee, Amazon, transportadoras regionais):
- recebe dezenas a centenas de encomendas por dia, muitas com endereço incompleto ou ambíguo;
- perde tempo digitando endereços e decidindo a ordem;
- roda quilômetros desnecessários, gastando combustível do próprio bolso;
- repete erros em endereços difíceis (entrada errada, portaria, horário);
- não sabe seu lucro real (combustível, manutenção, depreciação ficam invisíveis);
- trabalha com sinal de internet instável.

## Público-alvo inicial
Entregador autônomo brasileiro, 1 veículo (moto, carro, utilitário, van), 20–200 entregas/dia.
Expansão posterior (Fase 7): pequenas transportadoras, frotas próprias, farmácias, supermercados.
O MVP **não** é um sistema empresarial multiusuário.

## Diferenciais (hipóteses a validar — não comprovados)
| # | Diferencial | Hipótese de valor | Fase |
|---|---|---|---|
| 1 | Importação tolerante a endereços brasileiros (CEP, "s/n", complementos, lista colada) | Reduz tempo de cadastro da rota | MVP |
| 2 | Endereço ≠ parada ≠ encomenda (agrupamento automático) | Menos paradas, nada perdido | MVP |
| 3 | Memória privada de endereços (pino corrigido, entrada, observações) | Menos frustradas e voltas | MVP |
| 4 | Offline-first na execução | Funciona sem sinal | MVP |
| 5 | Qualidade da solução transparente ("aproximada", "restrição violada") | Confiança | MVP |
| 6 | Custo da rota em R$ (combustível) e ganho/hora | Decisão financeira | Beta |
| 7 | Reotimização explicada | Adaptação a frustradas/novas paradas | Beta |
| 8 | Smart Parking, Package Intelligence, Predictive Delivery, Copiloto IA | Produtividade | Fase 6 |

## Modelo de negócio (preliminar — não codificar valores)
Freemium SaaS: Free (≈20 paradas/rota), Pro (proposta R$ 19,90/mês), Premium (proposta R$ 34,90/mês),
possível passe diário. Implementado como **planos + entitlements configuráveis**; pagamentos só na Fase 5.
**Restrição crítica descoberta na Fase 0:** com APIs comerciais de matriz (ex.: Google Route Matrix),
uma única otimização de 100 paradas custaria ~US$ 51 — inviável para esse ticket. Ver
`docs/architecture/COST_MODEL.md`. A viabilidade do preço depende de roteamento self-hosted.

## Princípios
1. Resultado real medido > promessa de marketing.
2. Segurança e LGPD desde o início (dados de destinatários são de terceiros).
3. Uso com uma mão, parado; nada que incentive manipular o celular dirigindo.
4. Independência de fornecedor: toda dependência externa atrás de uma porta.
5. IA explica; serviços determinísticos decidem.

## Métricas de sucesso (a instrumentar)
Tempo para cadastrar rota · tempo de otimização · km percorridos vs. ordem original ·
entregas/hora · taxa de sucesso · correções de endereço · crashes · bateria · dados móveis ·
ganho líquido/hora · retenção D7/D30 · conversão free→pago · custo operacional por assinante.
Metodologia de comparação com concorrentes em `docs/research/COMPETITOR_ANALYSIS.md` §Metodologia.
