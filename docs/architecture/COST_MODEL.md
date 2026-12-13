# Modelo de Custos — Infraestrutura geográfica

_Versão 0.1 · Consultas em 2026-12-12 · Status: preliminar. Preços mudam: reverificar antes de contratar._
_Nenhum serviço pago foi contratado._

## 1. Hipóteses de uso (explícitas, a validar com usuários reais)
| Parâmetro | Valor | Justificativa |
|---|---|---|
| Dias trabalhados/mês | 26 | 6 dias/semana |
| Otimizações por rota/dia | 1,5 | 1 inicial + reotimizações parciais |
| Cache de geocodificação | 40% de acerto | endereços recorrentes + memória do usuário |
| Matriz por otimização | (n+1)² elementos | n paradas + origem (fim = origem) |
| Mix de usuários | 40% n=20, 35% n=50, 20% n=100, 5% n=200 | arbitrário — revisar após beta |
| Câmbio | não fixado | converter na data da decisão |

## 2. Crescimento quadrático da matriz
| Paradas | Elementos/otimização | Google Route Matrix Essentials (US$ 5/1000)¹ | Por usuário/mês (1,5×26) |
|---|---|---|---|
| 20 | 441 | US$ 2,21 | ~US$ 86 |
| 50 | 2.601 | US$ 13,01 | ~US$ 507 |
| 100 | 10.201 | US$ 51,01 | ~US$ 1.989 |
| 200 | 40.401 | US$ 202,00 | ~US$ 7.878 |

¹ Primeira faixa, sem descontos de volume e sem a cota gratuita mensal; cálculo apenas ilustrativo.
**Conclusão:** cobrar por elemento de matriz é incompatível com assinatura de ~R$ 20–35/mês. A matriz
precisa vir de **motor self-hosted** (OSRM/Valhalla/GraphHopper sobre OpenStreetMap), cujo custo é
infraestrutura fixa, não por elemento. Esta é a decisão financeira mais importante da Fase 0 (ADR-0003).

## 3. Volumes mensais agregados (mesmas hipóteses)
| Usuários ativos | Paradas/mês | Elementos de matriz/mês | Geocodificações/mês (pós-cache) | Otimizações/mês |
|---|---|---|---|---|
| 100 | 144.300 | 20,1 mi | 86.580 | 3.900 |
| 500 | 721.500 | 100,4 mi | 432.900 | 19.500 |
| 1.000 | 1,44 mi | 200,7 mi | 865.800 | 39.000 |
| 5.000 | 7,2 mi | 1,0 bi | 4,33 mi | 195.000 |
| 10.000 | 14,4 mi | 2,0 bi | 8,66 mi | 390.000 |

Usuários Free (≤20 paradas) consomem ~441 elementos/otimização; o risco de custo está nos usuários de
100–200 paradas — justamente o público pagante. Limitar Free por paradas também limita custo.

## 4. Provedores — custos e limites conhecidos
| Serviço | Provedor | Preço/limite encontrado | Fonte (consulta 2026-12-12) | Observação |
|---|---|---|---|---|
| Geocoding | Google | US$ 5/1000 (1ª faixa), 10k grátis/mês/SKU | developers.google.com/maps/billing-and-pricing/pricing | Termos restringem cache e uso com mapas não-Google — **verificar** |
| Route Matrix | Google | Essentials US$ 5/1000 elem. (10k grátis); Pro US$ 10/1000 | idem | Inviável (§2) |
| Routes | Google | Pro US$ 10/1000 | idem | |
| Geocoding/Matrix | Geoapify | Free 3.000 créditos/dia; plano pago a partir de ~US$ 59/mês (10k créditos/dia); matriz cobra por par | geoapify.com/pricing | Valores conflitantes em fontes secundárias — **verificar** |
| Mapas | Mapbox | SDK mobile por MAU, 25k MAU grátis; Vector Tiles 200k req grátis | mapbox.com/pricing | Preço acima da franquia não confirmado |
| Geocoding | Nominatim público (OSMF) | ~1 req/s, uso periódico por apps **desencorajado** | operations.osmfoundation.org/policies/nominatim | **Proibido como infraestrutura comercial**; self-host permitido |
| Tiles | tile.openstreetmap.org | política de uso restritiva | OSM tile usage policy | **Não usar em produção** |
| CEP | ViaCEP / BrasilAPI | gratuito | — | Termos e limites **não verificados** — verificar antes de usar |
| Matriz/rota | OSRM self-hosted | custo = VM | github.com/Project-OSRM (v26.11.0) | Licença BSD-2; dados OSM ODbL (atribuição obrigatória) |
| Otimização | OR-Tools | grátis (Apache-2.0), in-process | Maven Central 9.15.6755 | Custo = CPU do backend |
| OCR | ML Kit on-device | sem custo por chamada (a confirmar termos) | — | Fase 4 |
| IA generativa | a definir | por token | — | Fase 6; só Premium |

## 5. Infra self-hosted (a dimensionar por benchmark — sem números inventados)
Precisamos medir, na Fase 2:
1. RAM e disco do pré-processamento OSRM (MLD) para Sudeste e para Brasil completo. **Medido (13/12):** SP+Campinas
   (177 MB) pico 1,9 GB / 635 MB em disco; Sudeste (866 MB) passou de 7,6 GB e foi morto com 7,9 GB disponíveis —
   produção com Sudeste ou Brasil exige VM com mais RAM (ver `docs/research/OSRM_MEASUREMENTS.md`).
2. RAM em execução do `osrm-routed` para Brasil.
3. Latência de `/table` 201×201 e throughput por núcleo.
4. Tempo de OR-Tools por tamanho (10/20/50/100/200) em 1 vCPU.
Com isso, cotar VMs (ex.: Hetzner, OCI, AWS, Azure) e montar custo fixo por 1k usuários.

## 6. Geocodificação — estratégia de custo
1. Memória do usuário (grátis) → 2. cache local por `normalized_key` (respeitando termos) →
3. CEP para validar cidade/logradouro → 4. provedor pago barato → 5. futuramente Nominatim
self-hosted com dados OSM + base de CEP. Qualidade em endereços brasileiros (número da casa!) precisa
de benchmark com 200 endereços **sintéticos/públicos** antes da escolha.

## 7. Riscos financeiros
- Usar API por elemento acidentalmente em produção (custo explosivo) → alerta de orçamento + porta única.
- Usuários de 200 paradas no plano Free via contas múltiplas → rate limit + limites por dispositivo.
- Mudança de preço/termos de fornecedor → portas substituíveis.
- Custo de IA generativa sem teto → somente Premium, com cota.
- Câmbio US$/R$ afetando fornecedores dolarizados.
