# Análise de Concorrentes (preliminar)

_Consulta: 2026-12-12 · Fontes públicas (lojas de apps, sites, agregadores). Nenhum app foi instalado
ou inspecionado tecnicamente ainda. Tudo abaixo é **observação de fonte pública** ou **hipótese**._

## 1. Resumo
| Produto | Observado (fonte) | Preço observado | Lacunas/hipóteses |
|---|---|---|---|
| **Spoke** (ex-Circuit) | Free até 10 paradas/rota; planos pagos com paradas ilimitadas, importação de planilha, navegação Google embutida; foco no motorista solo (Spoke, Upper) | Lite €4,99/mês (página grega oficial); terceiros citam US$10 e US$20 | Preço BR não verificado; experiência com endereços BR desconhecida |
| **Routin** | Até 300 paradas/rota otimizadas grátis; ~5 s para 100 paradas (alegação da loja); importa CSV/KML/GPX/XLSX; notas e fotos; abre Google Maps/Waze (App Store) | Mensal US$ 9,99; créditos US$ 2,99–11,99 | Modelo de créditos; o que consome crédito não está claro |
| **Geo2** | Planejador multi-paradas com assistente de voz IA; >150 paradas; checklist de veículo (Capterra, App Store) | Free 15 paradas; pago não encontrado | — |
| **RotaZapZap** | Não encontrado na busca | — | Pesquisar nas lojas BR |
| **VamAI** | Não encontrado na busca | — | Pesquisar nas lojas BR |
| **Routal** | Não pesquisado nesta sessão | — | Pendente |
| Saipos (referência, segmento restaurante) | Roteirização com plano grátis de 100 pedidos/mês | a partir de R$ 49,90 | Público diferente |

## 2. Padrões observados no mercado
- Free tier limitado por **paradas por rota** é o padrão (10–20). Routin é a exceção (300 grátis + créditos).
- Navegação é delegada a Google Maps/Waze — confirma nossa decisão de não construir navegação própria no MVP.
- Importação de planilha é recurso pago em alguns (Spoke).
- Assinaturas na faixa US$ 5–20/mês → nossa proposta de R$ 19,90–34,90 é compatível, **desde que o custo
  variável seja baixo** (ver COST_MODEL).

## 3. Oportunidades (hipóteses)
1. Tratamento específico de endereço brasileiro (CEP, s/n, condomínio, "fundos", "casa 2").
2. Memória de endereços e agrupamento endereço/parada/encomenda.
3. Finanças do entregador (custo/km, ganho/hora) — não vimos isso nos concorrentes pesquisados.
4. Transparência de qualidade da otimização e explicação de reotimização.
5. Offline robusto.

## 4. Metodologia de benchmark contra concorrentes (proposta)
- Conjuntos de paradas **sintéticos** em 3 cidades (densa, média, espalhada), tamanhos 20/50/100/200,
  publicados em `tests/benchmarks/datasets` com sementes reprodutíveis.
- Mesmo ponto de partida, mesmo fim, mesmo veículo (carro), sem janelas e depois com janelas.
- Métricas: distância e duração totais segundo **o mesmo motor de referência** (OSRM) aplicadas à ordem
  produzida por cada app; tempo para cadastrar; tempo de otimização; restrições violadas.
- Coleta manual pelo PO nos apps concorrentes (uso normal, contas próprias, sem automação que viole
  termos de uso, sem engenharia reversa de APIs privadas).
- Registrar data, versão do app e dispositivo.

## 5. Próximos passos de pesquisa
- Buscar RotaZapZap, VamAI e Routal diretamente na Google Play/App Store BR (requer navegação manual ou
  browser — pode ser feito na próxima sessão).
- Ler avaliações públicas (1–3 estrelas) para mapear dores recorrentes.
- Entrevistar 5–10 entregadores (roteiro a criar).

## Fontes
- https://spoke.com/route-planner/pricing/gr
- https://www.upperinc.com/blog/circuit-pricing/
- https://apps.apple.com/BR/app/id1608488021 (Routin)
- https://www.capterra.com/p/10045747/Geo2-Delivery-Route-Planner/
- https://apps.apple.com/hn/app/geo2-route-planner/id1594180686
- https://saipos.com/sistema/roteirizacao-de-entregas
