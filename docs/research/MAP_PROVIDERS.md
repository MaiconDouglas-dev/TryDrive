# Provedor do mapa de fundo — opções para a 014-B.2

_Pesquisa de 2026-12-26 nas páginas oficiais ligadas abaixo. Nenhuma conta, contratação, SDK ou download. Preços em US$,
sem impostos. O desenho do mapa no app é o MapLibre (ADR-0006); aqui se decide só quem fornece os mapas._

## Opções

| | A. Stadia Maps (hospedado) | B. Protomaps em servidor próprio |
|---|---|---|
| O que é | API de mapas vetoriais prontos | um arquivo com o mapa, servido do nosso armazenamento |
| Custo | grátis até 200 mil créditos/mês, sem excedente; Starter US$ 20/mês com 1 milhão, depois US$ 0,03 por mil. Mapa vetorial: 1 crédito por bloco | sem licença a pagar; só armazenamento e tráfego. A calculadora deles estima US$ 11,45/mês na Cloudflare para 625 mil sessões |
| Uso permitido | grátis **só para desenvolvimento, teste e demonstração**; empresa com fins lucrativos exige plano pago | livre, sob a licença dos dados |
| Licença e crédito na tela | crédito obrigatório, sem esconder; dados do OpenStreetMap | "© OpenStreetMap" obrigatório (ODbL) |
| Cache no aparelho | permitido para uso offline em app, até 100 MB por aparelho; cache em servidor é proibido | sem limite de terceiro |
| Privacidade | o provedor recebe o IP do aparelho e a região vista, que é a vizinhança da entrega. Há endpoints na União Europeia e acordo de tratamento de dados | nada vai a um provedor de mapas; fica com a nossa hospedagem |
| Trabalho | chave por ambiente e estilo claro/escuro; há guia para Flutter | recortar SP + Campinas, hospedar, atualizar e cuidar do estilo e das fontes |
| Limites e riscos | depende de terceiro; no grátis, sem créditos o mapa para | operação nossa; exige baixar o recorte e escolher a hospedagem, com autorização do PO |

Fontes: [preços da Stadia](https://stadiamaps.com/pricing/) · [termos da Stadia](https://stadiamaps.com/terms-of-service/)
(vigentes desde 2026-11-09) · [mapa da Protomaps](https://docs.protomaps.com/basemaps/downloads) ·
[calculadora da Protomaps](https://docs.protomaps.com/deploy/cost).

**Avaliada e não recomendada agora: MapTiler.** O grátis aceita pesquisa e desenvolvimento e o Flex custa US$ 30/mês, mas os
[termos](https://www.maptiler.com/terms/cloud/) proíbem extrair ou derivar dados do mapa sem permissão. Guardar o ponto que
a pessoa marcou pode cair nessa regra; seria preciso confirmar por escrito.

## Estimativa de uso (suposição, não medição)

15 blocos por ajuste × 10 ajustes por dia × 22 dias = 3.300 créditos por entregador ao mês. O plano grátis cobriria cerca de
60 pessoas em teste; o Starter, cerca de 300. A 3.3 (mapa da rota) usa mais e precisa ser medida.

## Recomendação

**A no alpha interno e B avaliada antes do piloto.** A A permite validar gestos, crédito, carregamento e desempenho sem
operar nada, e o seletor é substituível: trocar o provedor não muda a conferência. A B é melhor em privacidade e custo com
volume, e combina com o OSRM próprio.

A confirmar antes de contratar: se entregadores reais no alpha ainda contam como "teste" nos termos da Stadia (na dúvida,
Starter); se guardar o ponto marcado é aceito; e a base legal para enviar IP e região a outro país
(`docs/security/PRIVACY_BY_DESIGN.md` §7).

## Conferido na 014-B.2 (26/12/2026)

- **O plano grátis tem uma ressalva.** Nos termos, a seção 1 libera desenvolvimento, teste e demonstração; a seção 13 limita o
  grátis a fins não comerciais ou de avaliação, como prova de conceito. O TryDrive será comercial: usar o grátis só para
  avaliar o mapa por dentro, com dados de teste. **Antes de qualquer piloto, plano pago ou resposta escrita da Stadia.**
- Não há regra explícita sobre guardar o ponto que a pessoa marcou; segue a confirmar.
- Restrição de chave por aplicativo móvel não é documentada: a chave instalada no celular deve ser tratada como extraível.
- O estilo responde mesmo com chave inválida; só os blocos do mapa a recusam (401).
- Chave no cabeçalho é documentada, e **funciona para os blocos** (confirmado com chave real em 26/12/2026: 200 com chave, 401 sem).
- No SDK, `setHttpHeaders` manda a chave a qualquer origem; o app usa `setCustomHeaders` com filtro (014-B.2-R1). No iOS, um
  redirecionamento dentro do próprio provedor segue sem a chave: se a Stadia redirecionar blocos, eles falham no iOS.

**Decisões do PO:** provedor, orçamento e autorização para criar a conta (A) ou baixar o recorte e hospedar (B).
