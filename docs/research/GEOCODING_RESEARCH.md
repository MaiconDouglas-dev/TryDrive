# Pesquisa preliminar de geocodificação para o Brasil (preparação do ciclo 2.4)

_2026-12-13 · CTO REVIEW 003, atualizado em 2026-12-15 (CTO REVIEW 004, §6) · Status: **CNEFE de São Paulo + Campinas baixado (autorizado em 2026-12-15) e carregado; `CnefeGeocoder` implementado e medido (§8). Nenhum endereço enviado a terceiros; provedores externos não avaliados.**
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

## 6. Viabilidade do CNEFE (CTO REVIEW 004, Missão 5) — antes de qualquer download

Consultado em 2026-12-15. Nada foi baixado além da listagem pública dos diretórios e da nota metodológica (PDF).

### 6.1 Fonte oficial e versão
- **Fonte:** FTP público do IBGE, `https://ftp.ibge.gov.br/Cadastro_Nacional_de_Enderecos_para_Fins_Estatisticos/Censo_Demografico_2022/`
  (a página do diretório diz que todos os arquivos ali são públicos).
- **Dois produtos diferentes:**
  | Produto | Caminho | Conteúdo | Data |
  |---|---|---|---|
  | Coordenadas dos endereços | `Coordenadas_enderecos/UF/` | coordenadas + espécie (sem o texto completo do endereço) | 2024-01/02 |
  | **CNEFE completo** | `Arquivos_CNEFE/CSV/UF/` e `…/CSV/Municipio/<UF>/` (também GeoJSON) | **texto completo do endereço + coordenadas + nível de geocodificação + espécie** | 2024-05-20 (RO corrigido em 2024-06-12; GeoJSON 2024-09-10) |
- **Versão mais atual:** Censo Demográfico 2022, publicação de 2024 (Notas metodológicas n. 04). Não há versão mais
  nova no diretório. O cadastro se renova integralmente só a cada censo; entre censos há atualizações pontuais
  não publicadas como novo arquivo.
- O produto que serve à geocodificação é o **CNEFE completo**.

### 6.2 Tamanhos (compactados, lidos da listagem do FTP)
| Arquivo | Tamanho |
|---|---|
| `Arquivos_CNEFE/CSV/UF/35_SP.zip` (estado de SP) | **1,0 GB** |
| `Arquivos_CNEFE/CSV/Municipio/35_SP/3550308_SAO_PAULO.zip` | **177 MB** |
| `Arquivos_CNEFE/CSV/Municipio/35_SP/3509502_CAMPINAS.zip` | **14 MB** |
| `Coordenadas_enderecos/UF/35_SP.zip` (só coordenadas) | 114 MB |
| Dicionário (`Dicionario_CNEFE_…xls`) | 13 KB |

Tamanho descompactado: **não informado** na listagem. Estimativa a confirmar depois do download: CSV texto costuma
compactar 5–8×, então ~1–1,4 GB para a capital e 5–8 GB para o estado.

### 6.3 Estrutura dos dados (Quadro 1 da nota metodológica n. 04)
Uma linha por **espécie** em cada endereço (um prédio com lojas e apartamentos aparece várias vezes).
- Identificação: `COD_UNICO_ENDERECO`, `COD_UF`, `COD_MUNICIPIO`, `COD_DISTRITO`, `COD_SUBDISTRITO`, `COD_SETOR`,
  `NUM_QUADRA`, `NUM_FACE`.
- Endereço: `CEP`, `DSC_LOCALIDADE`, `NOM_TIPO_SEGLOGR` (tipo, ex. RUA), `NOM_TITULO_SEGLOGR` (título, ex. DOUTOR),
  `NOM_SEGLOGR` (nome), `NUM_ENDERECO`, `DSC_MODIFICADOR` (ex. SN, KM), `NOM_COMP_ELEM1..5` / `VAL_COMP_ELEM1..5`
  (complemento: BLOCO, APARTAMENTO, LOTE…).
- Geografia: `LATITUDE`, `LONGITUDE`, **`NV_GEO_COORD`**.
- Espécie: `COD_ESPECIE` (1 domicílio particular, 2 coletivo, 3–6 e 8 estabelecimentos, 7 em construção),
  `DSC_ESTABELECIMENTO` (nome livre do estabelecimento), indicadores de múltiplas unidades, `COD_TIPO_ESPECIE`
  (101 casa, 102 casa de vila/condomínio, 103 apartamento, 104 outros).
- **Não há dados de moradores** (nome, documento): a nota cita a obrigação legal de sigilo estatístico. Há nome de
  estabelecimentos (dado de fachada, público).

### 6.4 Níveis e precisão de geocodificação (`NV_GEO_COORD`)
| Valor | Significado | Uso no produto |
|---|---|---|
| 1 | Endereço — coordenada original do Censo 2022 (coletada "o mais próximo possível do acesso à unidade") | precisão de imóvel |
| 2 | Endereço — coordenada modificada (apartamentos no mesmo número) | precisão de imóvel |
| 3 | Endereço — coordenada estimada (sem coordenada ou inválida) | **imóvel estimado: confiança menor** |
| 4 | Face de quadra | **não é imóvel** — no máximo "trecho da rua" |
| 5 | Localidade | **não é imóvel** |
| 6 | Setor censitário | **não é imóvel** |

A nota **não informa erro posicional em metros** para nenhum nível. Regra do produto (CTO REVIEW 004): níveis 4–6
nunca viram "localização precisa do imóvel"; ficam marcados como aproximados e pedem confirmação.

Volume: 106.814.877 endereços no Brasil; no estado de SP, ~22,9 milhões de registros (somando as espécies da
Tabela 1 da nota).

### 6.5 Licença e reutilização comercial — **NÃO CONFIRMADA**
- A nota metodológica e a listagem do FTP **não trazem licença**. A listagem diz só que os arquivos são públicos.
- A nota cita expressamente como usos potenciais "estruturar rotas mais eficientes, beneficiando tanto empresas e
  transportadoras" e "identificação de endereços específicos": a finalidade do produto é compatível, mas isso **não é
  licença**.
- Achado de busca (não verificado na fonte): páginas do governo vinculadas ao IBGE aparecem publicadas sob
  **CC BY-ND 3.0** (permite uso comercial com atribuição, **sem obras derivadas**). Se isso valer para o CNEFE, um
  índice de geocodificação derivado precisa de análise jurídica.
- **Ação:** antes do lançamento, confirmação formal com o IBGE (canal de atendimento) ou parecer jurídico. Para
  desenvolvimento e benchmark interno, o risco é baixo; para produção, é decisão do PO com o jurídico.

### 6.6 Plano de importação e indexação (separado dos dados pessoais)
- **Schema próprio `geo`** (dados públicos), sem relação de chave estrangeira com tabelas de usuários. Endereços de
  destinatários continuam em `addresses`/`routes`, isolados por usuário. Atualizar ou recarregar o CNEFE nunca toca em
  dado pessoal.
- **Carga:** recorte da cobertura do OSRM (bbox SP + Campinas) a partir dos arquivos por município — ou do arquivo do
  estado filtrado por coordenada —, via `COPY` em tabela de *staging* e depois `INSERT … SELECT` normalizado.
- Tabelas propostas:
  - `geo.cnefe_address` (um endereço por `COD_UNICO_ENDERECO`, espécies agregadas): município, CEP, tipo/título/nome
    do logradouro, chave normalizada do logradouro (mesma normalização do parser do ciclo 4), número, modificador,
    complemento resumido, `geom geography(Point)`, `nv_geo_coord`.
  - `geo.cnefe_street` (distintos por município + nome normalizado + CEP): onde a busca aproximada acontece, num
    conjunto muito menor que o de endereços.
- Índices:
  - exato: `btree (municipio, street_key, numero)` e `btree (cep, numero)`;
  - aproximado: `gin (street_key gin_trgm_ops)` em `geo.cnefe_street` com **`pg_trgm`**; acentos já removidos na
    normalização (com **`unaccent`** como apoio na consulta);
  - espacial: `gist (geom)` para busca reversa e para checar distância entre candidatos.
- **Estimativas a medir depois da carga** (não são resultados): ~6–7 milhões de linhas para SP + Campinas; 2–4 GB em
  disco com índices; carga em minutos, com `maintenance_work_mem` de 256–512 MB para os índices. O Postgres de dev
  roda no mesmo Docker de 8 GB que o OSRM: a carga deve rodar com o OSRM parado.

### 6.7 Arquitetura proposta para o ciclo 2.4
- `GeocodingPort` no módulo novo `geocoding`: entrada = endereço já separado pelo parser; saída = **lista de
  candidatos** ordenada, cada um com coordenada, nível de precisão (`ROOFTOP`, `ROOFTOP_ESTIMATED`, `STREET_SEGMENT`,
  `LOCALITY`, `CEP`, `NOT_FOUND`), confiança (0–1) e motivo.
- Implementação `CnefeGeocoder` (local). Provedor externo fica atrás da mesma porta, como reserva, só depois de
  autorizado.
- **Cache:** resultados do CNEFE podem ser guardados (dado nosso). Resultados de provedor externo seguem os termos de
  cada um (Google: no máximo 30 dias).
- **Ambiguidade:** mais de um candidato com confiança parecida ⇒ o app mostra as opções e o entregador escolhe. Nada
  é escolhido em silêncio.
- **Correção manual:** pino do usuário vira `MANUAL` e tem precedência, guardado na memória individual (privada).

### 6.8 Benchmark de geocodificação (quando autorizado)
- **Dev × avaliação separados:** amostras distintas do CNEFE (sementes diferentes, setores censitários diferentes),
  para não calibrar e medir no mesmo conjunto.
- **Ruído sintético** (abreviações, sem CEP, bairro trocado, número errado em ±2) mede normalização e correspondência,
  **não** a precisão geográfica da base.
- **Referência independente:** locais públicos com coordenada verificável (ex.: estações de metrô, escolas e
  hospitais públicos, prédios públicos com endereço oficial), conferidos à mão no mapa. Não usa endereço de cliente.
- Métricas: taxa de encontrados, acerto de logradouro, acerto de número, erro em metros (mediana e p95), falsos
  positivos (candidato confiante e errado), ambíguos, latência, custo; recortes urbano, periférico e rural.
- Provedores externos: pelo menos dois, recebendo **só** endereços públicos da referência. Precisa de autorização
  (cadastro/chave e possível custo).

### 6.9 O que preciso que o PO autorize
1. Baixar `3550308_SAO_PAULO.zip` (177 MB) e `3509502_CAMPINAS.zip` (14 MB) — **recomendado para começar** — ou o
   estado inteiro (1,0 GB), do FTP oficial do IBGE, guardados fora do Git.
2. Usar o CNEFE em desenvolvimento enquanto a licença para uso comercial é confirmada.
3. (Depois) criar contas de teste em dois provedores externos para o benchmark comparativo.

## 7. Inteligência geográfica — preparação (CTO REVIEW 004, Missão 6)

Só especificação: nada disto está implementado. Os limites abaixo são **hipóteses** a calibrar com dados verificados
(§6.8), configuráveis por contexto.

| Recurso | Regra |
|---|---|
| Correção manual de pino | O entregador arrasta o pino; vira `MANUAL`, com data e autor; tem precedência sobre o geocodificador. Guarda a coordenada anterior (auditoria) |
| Memória individual de endereços | Chave = endereço normalizado + número + complemento, **por usuário**. Guarda pino, entrada, observações. Nunca é compartilhada (colaboração é fase futura) |
| Localização imprecisa | Sinaliza quando: nível do geocodificador ≠ imóvel; encaixe na via > limite (hipótese urbana 50 m sinaliza / 150 m exige revisão); confiança baixa; candidatos ambíguos |
| Distância de encaixe | Medida pelo OSRM (`/nearest` ou `waypoint.distance`) para cada parada; somada ao nível de precisão, nunca usada sozinha |
| Fora da cobertura | Ponto fora do polígono coberto pelo OSRM e/ou pela base CNEFE carregada ⇒ `OUT_OF_COVERAGE`, explicado ao usuário; não otimiza com distância inventada |
| Confirmação de agrupamento | **Proximidade sozinha não prova que duas encomendas são a mesma parada.** Junta só com mesmo logradouro normalizado **e** mesmo número **e** complemento compatível (mesmo prédio/entrada) **e** precisão de imóvel nos dois. Perto mas com número, entrada ou complemento diferentes ⇒ **sugestão** de juntar, nunca junção automática. Precisão só de rua/CEP ⇒ "precisa revisão" |

Em todos os casos: nada é descartado, fundido ou separado em silêncio; toda mudança de agrupamento é decisão visível do
usuário e fica no histórico.

## 8. Implementação e medições (ciclo 2.4, 2026-12-15)

### 8.1 Carga real (substitui as estimativas de §6.6)
| Item | Medido |
|---|---|
| Arquivos | São Paulo 177 MB (CSV 945 MB, 5.689.391 registros) + Campinas 14 MB (CSV 100 MB, 574.086) |
| Níveis (`NV_GEO_COORD`) | 1: 81,8% · 2: 15,4% · 3: 2,0% · 4: 0,8% · 5–6: < 0,02% |
| Agregado | 60.535 logradouros; 2.582.367 números (99,0% com melhor nível 1) |
| Tempo de carga | 70 s (COPY 27 s + agregação 40 s + ANALYZE) |
| RAM do Postgres | pico 415 MB |
| Disco (com índices) | 710 MB |

Estimativa de §6.6 (6–7 milhões de linhas, 2–4 GB) estava alta: como cada número vira um ponto (apartamentos agregados),
a base ficou com 2,6 milhões de pontos e 710 MB.

### 8.2 Como o `CnefeGeocoder` decide
1. Município pela cidade (fora da base ⇒ `OUT_OF_COVERAGE`); sem cidade, pelo CEP.
2. Logradouro: trigramas (`pg_trgm`) sobre o **nome** (`name_key`) + igualdade com a forma completa. Busca pelo índice
   de trigramas forçada (`municipio + 0`): 23 → 4,5 ms em São Paulo.
3. Número exato ⇒ ponto do imóvel com a precisão do IBGE (1–2 `ROOFTOP`, 3 `ROOFTOP_ESTIMATED`, 4 `STREET_SEGMENT`,
   5–6 `LOCALITY`). Número inexistente ⇒ vizinho de mesma paridade como `STREET_SEGMENT`. Sem número ⇒ `STREET`.
4. Confiança = similaridade × fator do número × fator da precisão, ± CEP. Penalidades com motivo exposto:
   `CEP_MISMATCH`, `FAR_FROM_CEP_AREA` (CEP de outra região, > 1 km do endereço mais próximo desse CEP),
   `STREET_TYPE_MISMATCH`, `HOMONYM_STREETS` (dois logradouros com o mesmo nome e CEP ausente ou desconhecido).
5. Status: `AMBIGUOUS` (candidatos parecidos a > 50 m), `NEEDS_REVIEW` (confiança < 0,70 **ou** qualquer sinal de risco
   acima), `MATCHED`, `NOT_FOUND`, `OUT_OF_COVERAGE`.

**Calibração:** o limiar 0,70 foi escolhido pela varredura nas metades de **desenvolvimento**. As regras de
`STREET_TYPE_MISMATCH`, `HOMONYM_STREETS` e `FAR_FROM_CEP_AREA` vieram da análise dos casos com discordância > 150 m da
referência OSM **inteira** (não só da metade de desenvolvimento): a metade de avaliação do OSM está parcialmente
contaminada para essas três regras. A amostra CNEFE de avaliação não foi usada em nenhuma decisão.

### 8.3 Correspondência na própria base (CNEFE + ruído sintético)
Mede normalização e busca, **não precisão geográfica** (a verdade é a própria base).

Gerado em 2026-12-15. Amostra por conjunto: 1000 números com coordenada de imóvel (NV 1–2). Acerto = mesmo logradouro e mesmo número.
**Mede normalização e busca, não precisão geográfica.** Falso positivo = status MATCHED com ponto a mais de 50 m do verdadeiro.

| Conjunto | Variante | Encontrados | Logradouro certo | Número certo | Erro mediana (m) | Erro p95 (m) | MATCHED | NEEDS_REVIEW | AMBIGUOUS | Falsos positivos | Latência mediana (ms) | Latência p95 (ms) |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| desenvolvimento | LIMPO | 99.9% | 99.9% | 99.9% | 0.0 | 0.0 | 99.7% | 0.0% | 0.2% | 0.0% | 8.1 | 14.5 |
| desenvolvimento | ABREVIADO | 99.9% | 99.9% | 99.9% | 0.0 | 0.0 | 99.7% | 0.0% | 0.2% | 0.0% | 7.8 | 13.8 |
| desenvolvimento | SEM_CEP | 100.0% | 99.1% | 99.1% | 0.0 | 0.0 | 88.2% | 10.7% | 1.1% | 0.5% | 5.8 | 11.7 |
| desenvolvimento | SEM_TIPO_TITULO | 100.0% | 98.0% | 98.0% | 0.0 | 0.0 | 84.7% | 12.3% | 3.0% | 0.0% | 5.6 | 11.4 |
| desenvolvimento | ERRO_DIGITACAO | 96.0% | 94.2% | 94.2% | 0.0 | 0.0 | 49.5% | 40.6% | 5.9% | 0.2% | 4.7 | 10.1 |
| desenvolvimento | CEP_ERRADO | 100.0% | 99.0% | 99.0% | 0.0 | 0.0 | 82.0% | 16.3% | 1.7% | 0.0% | 7.3 | 13.4 |
| avaliação | LIMPO | 99.8% | 99.8% | 99.8% | 0.0 | 0.0 | 99.6% | 0.0% | 0.2% | 0.0% | 7.9 | 13.6 |
| avaliação | ABREVIADO | 99.8% | 99.8% | 99.8% | 0.0 | 0.0 | 99.6% | 0.0% | 0.2% | 0.0% | 7.8 | 13.5 |
| avaliação | SEM_CEP | 99.9% | 98.7% | 98.7% | 0.0 | 0.0 | 88.3% | 10.6% | 1.0% | 0.3% | 6.1 | 12.4 |
| avaliação | SEM_TIPO_TITULO | 100.0% | 98.3% | 98.3% | 0.0 | 0.0 | 85.2% | 12.3% | 2.5% | 0.3% | 6.1 | 13.0 |
| avaliação | ERRO_DIGITACAO | 95.5% | 93.3% | 93.3% | 0.0 | 0.0 | 50.9% | 37.4% | 7.2% | 0.2% | 4.8 | 9.8 |
| avaliação | CEP_ERRADO | 99.9% | 98.9% | 98.9% | 0.0 | 0.0 | 81.8% | 16.3% | 1.8% | 0.0% | 7.2 | 12.7 |

#### Varredura de limiar — desenvolvimento, todas as variantes (erro > 50 m)

| Limiar | Sairia MATCHED | Falso positivo entre MATCHED |
|---|---|---|
| 0.40 | 96.1% | 0.3% |
| 0.50 | 94.5% | 0.2% |
| 0.60 | 93.1% | 0.2% |
| 0.65 | 91.0% | 0.1% |
| 0.70 | 88.0% | 0.2% |
| 0.75 | 67.0% | 0.1% |
| 0.80 | 64.1% | 0.1% |

#### Varredura de limiar — avaliação, todas as variantes (erro > 50 m)

| Limiar | Sairia MATCHED | Falso positivo entre MATCHED |
|---|---|---|
| 0.40 | 95.7% | 0.3% |
| 0.50 | 94.2% | 0.2% |
| 0.60 | 92.7% | 0.2% |
| 0.65 | 90.9% | 0.2% |
| 0.70 | 88.2% | 0.2% |
| 0.75 | 66.9% | 0.2% |
| 0.80 | 63.9% | 0.2% |


### 8.4 Referência independente — 2.516 locais públicos do OpenStreetMap
Escolas, postos de saúde, hospitais, delegacias, órgãos públicos… com rua, número e cidade no OSM. A distância é a
**discordância entre duas fontes independentes** (o ponto OSM de um polígono é o centro do lote; o OSM também erra).

Gerado em 2026-12-15. 2516 locais públicos com rua, número e cidade no OSM (SP + Campinas). Erro = distância entre o ponto do geocodificador e o ponto OSM (**discordância entre fontes**, não erro comprovado). Rural: não há na área carregada.

| Recorte | Locais | Encontrados | MATCHED | NEEDS_REVIEW | AMBIGUOUS | NOT_FOUND | Número exato | Precisão de imóvel | Mediana (m) | p95 (m) | Mediana só imóvel (m) | p95 só imóvel (m) | > 150 m (todos) | MATCHED a > 150 m | Latência mediana (ms) | Latência p95 (ms) |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| São Paulo — centro expandido (< 8 km da Sé) | 1147 | 98.6% | 77.5% | 20.0% | 1.1% | 1.4% | 84.2% | 81.6% | 40 | 205 | 38 | 172 | 8.1% | 4.2% | 7.6 | 12.8 |
| São Paulo — periferia (≥ 8 km da Sé) | 1128 | 97.2% | 69.1% | 25.4% | 2.6% | 2.8% | 75.6% | 75.0% | 45 | 496 | 38 | 351 | 13.3% | 6.3% | 7.5 | 13.5 |
| Campinas | 241 | 95.9% | 74.3% | 19.5% | 2.1% | 4.1% | 80.9% | 80.5% | 23 | 381 | 21 | 327 | 11.7% | 3.9% | 7.3 | 13.9 |
| Todos — desenvolvimento (linhas pares) | 1258 | 97.6% | 73.4% | 22.4% | 1.7% | 2.4% | 79.7% | 78.1% | 41 | 327 | 37 | 252 | 10.3% | 4.8% | 7.5 | 13.1 |
| Todos — avaliação (linhas ímpares) | 1258 | 97.8% | 73.4% | 22.3% | 2.0% | 2.2% | 80.4% | 79.0% | 41 | 338 | 37 | 205 | 11.2% | 5.3% | 7.5 | 13.6 |
| Todos | 2516 | 97.7% | 73.4% | 22.4% | 1.9% | 2.3% | 80.0% | 78.5% | 41 | 336 | 37 | 227 | 10.8% | 5.0% | 7.5 | 13.3 |

Precisão do melhor candidato (todos): {ROOFTOP=1959, ROOFTOP_ESTIMATED=17, STREET_SEGMENT=482}. Fora da cobertura: 0.

#### Varredura de limiar — OSM desenvolvimento (discordância > 150 m)

| Limiar | Sairia MATCHED | Falso positivo entre MATCHED |
|---|---|---|
| 0.40 | 89.5% | 7.7% |
| 0.50 | 76.6% | 5.7% |
| 0.60 | 75.8% | 5.2% |
| 0.65 | 75.2% | 5.0% |
| 0.70 | 75.0% | 4.9% |
| 0.75 | 59.9% | 4.6% |
| 0.80 | 59.8% | 4.7% |

#### Varredura de limiar — OSM avaliação (discordância > 150 m)

| Limiar | Sairia MATCHED | Falso positivo entre MATCHED |
|---|---|---|
| 0.40 | 89.8% | 8.6% |
| 0.50 | 77.0% | 5.6% |
| 0.60 | 76.3% | 5.3% |
| 0.65 | 75.5% | 5.3% |
| 0.70 | 75.4% | 5.2% |
| 0.75 | 59.3% | 4.2% |
| 0.80 | 59.1% | 3.9% |


Leitura:
- 97,8% encontrados na metade de avaliação; 73% saem `MATCHED`, 22% `NEEDS_REVIEW` (o app pede confirmação).
- Nos pontos de imóvel, discordância mediana de 37 m e p95 de ~205–250 m.
- **5% dos `MATCHED` ficam a mais de 150 m do ponto OSM.** Os casos olhados um a um são: lotes grandes (campus, escolas),
  mesmo nome com CEP desconhecido em outro bairro e possíveis erros do OSM. Não há como separar sem conferência em campo.
- Periferia pior que centro (MATCHED > 150 m: 6,3% × 4,2%). **Rural: a área carregada não tem.**

### 8.5 Distância de encaixe na via com pontos verificados (limites 50/150 m)
3.000 pontos de imóvel do CNEFE (nível 1, logo corretos por construção) enviados ao OSRM local (`/nearest`):

| Recorte | Pontos | Mediana (m) | p90 (m) | p95 (m) | p99 (m) | > 50 m | > 100 m | > 150 m | > 300 m |
|---|---|---|---|---|---|---|---|---|---|
| centro | 488 | 4.0 | 12.4 | 16.0 | 30.6 | 0.2% | 0.0% | 0.0% | 0.0% |
| periferia | 2150 | 3.7 | 13.3 | 24.2 | 48.7 | 0.9% | 0.2% | 0.0% | 0.0% |
| campinas | 362 | 4.4 | 9.7 | 12.9 | 33.8 | 0.3% | 0.3% | 0.3% | 0.0% |
| todos | 3000 | 3.8 | 12.7 | 21.2 | 44.9 | 0.7% | 0.2% | 0.1% | 0.0% |

- **Falso alarme** dos limites urbanos hipotéticos: 0,7% dos pontos corretos passariam de 50 m e 0,1% de 150 m. Os
  limites quase nunca acusam um ponto certo.
- **Ainda não medido:** a capacidade de DETECTAR um ponto errado (pontos deslocados de propósito). Os limites seguem
  como hipótese até essa medição; rural sem dados.

### 8.6 Provedores externos
**Não avaliados.** Exigem conta/chave e possivelmente custo: aguardam autorização do PO. O benchmark está pronto para
recebê-los com os mesmos 2.516 locais públicos (nenhum endereço de destinatário).

## 9. Ciclo 2.5 (CTO REVIEW 005) — correções e avaliação independente nova
- **Grupos espaciais (V9):** os pontos de cada número são agrupados por DBSCAN (40 m, SIRGAS 2000 / UTM 23S) antes do
  centroide. Recarga: 103 s, 441 MB de RAM; **756 MB** em disco após `VACUUM FULL`; 2,77 milhões de pontos;
  **94.841 números (3,7%) têm mais de um grupo** — antes viravam um centroide no meio do caminho; agora são candidatos
  distintos (`AMBIGUOUS` quando longe).
- **Consulta:** UF, bairro e complemento; sufixo (150A), KM, quadra/lote e SN tratados; `MATCHED` só com imóvel +
  número exato + nenhum sinal de risco (`CEP_MISMATCH` com CEP conhecido, `IBGE_ESTIMATED_COORDINATE`,
  `DISPERSED_POINTS`, `NUMBER_NOT_FOUND`, `NUMBER_SUFFIX_IGNORED`, homônimos…); CEP antes do LIMIT; ordem determinística;
  `NOT_LOADED` × `UNAVAILABLE` × `NOT_FOUND` × `OUT_OF_COVERAGE`; proveniência; limiares em `di.geocoding.*`.
- **Amostra independente NOVA (nunca usada em calibração):** 12.648 estabelecimentos comerciais do OSM. 99,0%
  encontrados; imóvel: discordância mediana **17 m**, p95 ~95 m; **1,9%** dos `MATCHED` a > 150 m; mas **42% em
  revisão** (54% `MATCHED`). Tabela completa em `docs/research/END_TO_END_BENCHMARK.md`. Extração:
  `infrastructure/geocoding/osm_reference.py … commerce`.
- **Provedores externos:** comparação preparada (mesmas amostras públicas), não executada — exige autorização.
