# Pesquisa preliminar de geocodificação para o Brasil (preparação do ciclo 2.4)

_2026-12-13 · CTO REVIEW 003 · Status: **pesquisa de mesa, nada integrado, nenhum endereço enviado a terceiros.**
Preços e termos mudam: tudo marcado "não confirmado" precisa ser conferido na fonte oficial antes de qualquer decisão._

## 1. O que importa para o produto
| Critério | Por quê |
|---|---|
| Precisão por número de imóvel | parada no lugar errado = entrega frustrada; "rua" não basta para agrupar prédios |
| Cobertura no Brasil (capitais, periferias, interior, rural) | público são entregadores de marketplaces em todo o país |
| Custo por endereço | ~26 dias × 20–200 paradas por usuário; cache reduz muito (COST_MODEL.md) |
| Direito de armazenar o resultado | memória de endereços e cache só fazem sentido se pudermos guardar |
| Uso com mapa/rotas de outro fornecedor | nosso mapa e rotas não são do Google (OSRM + MapLibre) |
| Privacidade (LGPD) | endereço de destinatário é dado pessoal; quanto menos sair, melhor |

## 2. Candidatos
| Fonte | Modelo | Preço (fonte) | Armazenar resultado | Observações |
|---|---|---|---|---|
| **IBGE CNEFE 2022** | dados abertos, self-hosted | sem custo por consulta | sim (dado público; **confirmar licença**) | O Censo 2022 coletou coordenadas de **todos os endereços** do país pela primeira vez (domicílios, estabelecimentos, obras); precisão **variável** conforme o nível de geocodificação; publicado em 2024 [IBGE](https://censo2022.ibge.gov.br/en/news-by-state/39074-for-the-first-time-ever-ibge-releases-geographic-coordinates-of-addresses-in-brazil), [metadados](https://metadadosgeo.ibge.gov.br/geonetwork_ibge/srv/api/records/517d0180-659e-41d8-81d3-b10d44de9b11). IBGE não libera dados individuais de cada domicílio, só o endereço + coordenada. Referência de uso: pacote **geocodebr** (IPEA), que geocodifica sobre o CNEFE [CRAN](https://cran.r-universe.dev/geocodebr/geocodebr.pdf) |
| Google Geocoding | API paga | ~US$ 5/1.000 após 10 mil grátis/mês (terceiro, **não confirmado**) [Woosmap](https://www.woosmap.com/blog/google-maps-geocoding-api-pricing), [Google](https://developers.google.com/maps/documentation/geocoding/usage-and-billing?authuser=5) | **lat/lng só por até 30 dias**; `place_id` indefinido; download em massa proibido ([política oficial](https://developers.google.com/maps/documentation/geocoding/policies)) | Uso com mapa/rotas de outros fornecedores: termos específicos **não verificados** (página não carregou). Cache de 30 dias inviabiliza memória de endereços |
| Mapbox | API paga | temporária ~US$ 0,75/1.000 após 100 mil; permanente ~US$ 5/1.000 (terceiros, **não confirmado**) | só no modo **permanente** ([Mapbox](https://docs.mapbox.com/help/dive-deeper/understand-temporary-vs-permanent-geocoding/)) | v6 aceita lote de até 1.000 consultas por requisição ([blog](https://www.mapbox.com/blog/geocoding-v6)) |
| HERE | API freemium | cota mensal grátis (oficial); valores por 1.000 divergem entre terceiros | **não verificado** | [planos](https://developers.here.com/plans) |
| OpenCage | API paga, dados abertos (OSM e outros) | trial 2.500 req.; preços no site | **sim, permanente**, inclusive após cancelar ([OpenCage](https://opencagedata.com/pricing)) | qualidade de número de imóvel no Brasil depende do OSM — **precisa de teste** |
| Geoapify | API freemium | 3.000 créditos/dia grátis; US$ 59/mês por 10 mil/dia ([Geoapify](https://www.geoapify.com/pricing)) | terceiros divergem — **não confirmado** | 1 crédito por geocodificação simples |
| ViaCEP / BrasilAPI (CEP) | APIs públicas gratuitas | grátis | — | CEP → logradouro/bairro/cidade; BrasilAPI v2 devolve coordenadas "quando disponíveis" (terceiros); **sem limites oficiais publicados** — não servem de base comercial sem cache e plano B |
| Nominatim self-hosted (OSM) | self-hosted | custo de servidor | sim (ODbL) | números de imóvel no OSM brasileiro são esparsos; importação do Brasil é pesada — prioridade baixa |

## 3. Recomendação para o ciclo 2.4 (a decidir com PO/CTO)
1. **Base própria a partir do CNEFE 2022** (self-hosted em PostGIS): sem custo por consulta, sem restrição de
   armazenamento, sem enviar endereço de destinatário a ninguém. O parser e a chave normalizada do ciclo 4 servem
   para casar endereço digitado × CNEFE. Download do CNEFE (por UF) **precisa de autorização** — tamanho e licença a
   confirmar antes.
2. **Provedor comercial só como reserva** para o que o CNEFE não resolver, escolhido por benchmark e por termos de
   armazenamento compatíveis (OpenCage e Mapbox permanente são candidatos; Google tem cache de 30 dias).
3. **Benchmark sem dados reais de clientes:** o próprio CNEFE dá a verdade de campo — sortear endereços públicos do
   CNEFE, aplicar ruído de digitação (abreviações, falta de CEP, troca de bairro) e medir acerto por número, distância ao
   ponto verdadeiro e taxa de "não encontrado". Provedores externos só recebem esses endereços públicos sintéticos.

## 4. Limites de encaixe na via (revisados)
Medições do ciclo 2.2 com o OSRM real: Ilha Porchat (com ponte) 6 m; mar perto do Guarujá 248 m; Ilha Diana (só barco)
618 m; Ilha Barnabé 2.991 m. Hipóteses **experimentais** da CTO REVIEW 003, configuráveis por contexto:
| Contexto | Sinalizar possível imprecisão | Exigir revisão (conforme confiança da geocodificação) |
|---|---|---|
| Urbano (padrão) | > 50 m | > 150 m |
| Rural | a definir (proposta inicial > 150 m) | a definir (proposta inicial > 500 m) |
Não são definitivos. Calibração proposta: com o CNEFE como verdade de campo, medir a distribuição do encaixe de pontos
**corretos** (falso alarme) e de pontos deslocados de propósito (detecção) em amostras urbanas e rurais; escolher os
limites pela taxa de falso alarme aceitável. "Urbano/rural" pode vir da própria classificação do setor censitário.

## 5. Confirmação geográfica dos agrupamentos (antes de consolidar paradas)
Hoje a parada agrupa por **texto** (`grouping_basis = TEXTUAL_KEY`, preliminar). Com coordenadas:
1. Dentro de um grupo textual, calcular a maior distância entre os pontos geocodificados.
2. Todos com precisão de imóvel e dentro de um raio R (hipótese urbana: 30 m) ⇒ `GEO_CONFIRMED`.
3. Fora do raio, ou com precisão só de rua/CEP ⇒ o grupo vira "precisa revisão": o app mostra os pontos e o
   entregador decide juntar ou separar; nada se funde ou se separa em silêncio.
4. Chaves textuais diferentes que caem no mesmo ponto (ex.: "R." × "Rua" que escapou da normalização) ⇒ **sugestão**
   de juntar, nunca junção automática.
5. Correção manual (pino) vira `MANUAL` e tem precedência.
Mudanças previstas: `stop.grouping_basis` ganha `GEO_CONFIRMED` e `MANUAL`; a prévia da importação mostra o estado do
grupo. Raio R também é hipótese a calibrar com o CNEFE.
