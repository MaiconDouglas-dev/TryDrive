# Parser de endereços brasileiros — método e medição

_2026-12-12 · Fase 1, ciclo 4 · US-401, US-403, US-404._

## O que o parser faz
`AddressParser` (determinístico, sem serviço externo, sem IA) transforma uma linha colada em: logradouro,
número, complemento, bairro, cidade, UF, CEP e id da encomenda. Ordem de extração:

1. **Id da encomenda**: rotulado (`Pedido:`, `Rastreio`, `Código`...), `#id` no início, rastreio dos Correios
   (`BR123456789BR`), número longo (10–14 dígitos) ou prefixo de marketplace (`MLB12345678`) no início.
2. **CEP**: rotulado (`CEP: ...`), formatado (`01310-100`, `01.310-100`) ou 8 dígitos soltos. Rotulado em formato
   inválido (`1301-0000`, `CEP 2004`) vira `INVALID_CEP` — o hífen fora do lugar indica erro de digitação, então
   não é aproveitado mesmo com 8 dígitos.
3. **Segmentos rotulados** separados por `|` ou `;` (`Bairro: X | Cidade: Y/SP`), formato comum em exportações.
4. **UF e cidade no fim**: `Campinas - SP`, `campinas/sp`, `Rio de Janeiro RJ`. Sem `/`, `-` ou `,` antes, a UF só
   vale em maiúsculas (evita confundir "de", "da"). A cidade é o segmento anterior até a última vírgula ou " - ".
5. **Rua, número, complemento, bairro** no começo. Número dentro do nome não conta: logo após o tipo (`Rua 10`)
   ou seguido de "de" (`Rua 7 de Abril`). `S/N`, `s/n`, `sn` viram `S/N`.

**Princípio:** quando não há separador entre bairro e cidade (`Estr. Velha 1650 Boa Vista Goiânia/GO`), o trecho
vai para `unparsed` com `LOW_CONFIDENCE`, em vez de ser adivinhado. Dado errado é pior que dado ausente; com o
CEP presente, a geocodificação ainda localiza o ponto.

## Problemas detectados
| Código | Categoria (CTO REVIEW 002) | Regra |
|---|---|---|
| `MISSING_STREET` | impeditivo (`BLOCKING`) | rua ausente |
| `MISSING_NUMBER` | corrigível (`CORRECTABLE`) | número ausente (pode existir de fato) |
| `NO_NUMBER` | aviso | `S/N` |
| `INVALID_CEP` | corrigível | formato inválido ou CEP fora de todas as faixas |
| `CEP_STATE_MISMATCH` | corrigível | CEP fora da faixa da UF informada |
| `MISSING_LOCALITY` | precisa de localização (`NEEDS_LOCATION`) | sem CEP válido e sem cidade |
| `MISSING_CEP` | aviso | cidade sem CEP |
| `DUPLICATE_PARCEL` | impeditivo | mesmo id de encomenda em 2+ linhas (todas marcadas) |
| `POSSIBLE_DUPLICATE` | aviso | mesmo endereço e complemento, sem id de encomenda |
| `LOW_CONFIDENCE` | aviso | texto não classificado ou rua sem tipo conhecido |
| `LINE_TOO_LONG` | impeditivo | linha com mais de 300 caracteres (sai ao ser corrigida) |

Aviso não bloqueia; corrigível bloqueia até corrigir ou aceitar; impeditivo e "precisa de localização" só saem
corrigindo ou ignorando — aceitar é recusado (`ISSUE_NOT_ACCEPTABLE`).

**Agrupamento em paradas (RF-04.6):** a chave textual é **indicação preliminar**, não confirmação geográfica
(`basis = TEXTUAL_KEY`); o usuário pode separar uma linha (`standalone`) e a geocodificação (2.4) confirmará por
distância. Chave = rua normalizada + número + (CEP ou cidade/UF), **sem complemento**:
apartamentos do mesmo prédio viram uma parada com várias encomendas. Linhas sem número ou `S/N` nunca são
agrupadas (podem ser lugares diferentes). Nada é descartado: repetição vira problema para revisão.

**Normalização** (`AddressText`): sem acentos, maiúsculas, tipos expandidos (`R.`→RUA, `Av`→AVENIDA, `Estr.`→ESTRADA…)
e abreviações comuns (`Dr`→DOUTOR, `Sta`→SANTA…).

## Faixas de CEP por UF
Tabela dos Correios conforme [ruacep.com.br](https://www.ruacep.com.br/guias/postais/faixa-de-cep-por-estado/),
consultada em 2026-12-12 (a página não informa a data dos dados). DF e GO têm duas faixas; RR (69300–69399) fica
dentro da faixa de AM e é testada antes. Validar com a base oficial dos Correios antes do lançamento.

## Medição (US-403)
**Dataset:** 100 linhas sintéticas em 13 formatos, geradas por `tests/benchmarks/addresses/generate_synthetic.py`
(seed fixa, nenhum dado real), rotuladas com os campos e problemas esperados. O dataset foi escrito **antes** do
parser. Teste: `AddressParserBenchmarkTest` (grava `target/address-benchmark.md`).

**Resultado de 2026-12-12** (`./mvnw verify`):

| Campo | Acerto |
|---|---|
| rua, número, complemento, UF, CEP, id da encomenda | 100% |
| bairro | 88% |
| cidade | 88% |

| Detecção de problemas | Valor |
|---|---|
| Precisão | 1,000 |
| Revocação | 1,000 |
| Linhas 100% corretas | 88/100 |
| Linhas com `LOW_CONFIDENCE` | 12 |
| Paradas previstas | 81 (esperado: 81) |

As 24 divergências são bairro e cidade nas 12 linhas sem separador, todas marcadas `LOW_CONFIDENCE` (por projeto).
Um bug foi achado pela medição e corrigido (`CEP 1301-0000` aceito como válido).

**Limitações — estes números são otimistas:**
- O dataset e o parser foram escritos pela mesma pessoa; os formatos reais de Mercado Livre, Shopee, Amazon e
  transportadoras ainda não foram observados. **A medição real precisa de dados de campo** (Fase 4, com
  consentimento e anonimização).
- Bairro e cidade sem separador exigem uma base de municípios (IBGE, dado público) — candidato para melhoria.
- Não há validação de CEP × cidade/logradouro (exige base de CEP); só CEP × UF.
- Os pisos de regressão do teste (rua/número/CEP/id/UF ≥ 98%, bairro/cidade ≥ 85%, precisão/revocação ≥ 0,97)
  protegem contra piora, não atestam qualidade.
