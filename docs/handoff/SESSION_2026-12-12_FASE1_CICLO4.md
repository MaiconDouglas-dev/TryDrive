# Última sessão — 2026-12-12 (Fase 1, ciclo 4: endereços e importação)

_Handoffs anteriores: [ciclo 3](SESSION_2026-12-12_FASE1_CICLO3.md) · [ciclo 2](SESSION_2026-12-12_FASE1_CICLO2.md) · [ciclo 1](SESSION_2026-12-12_FASE1_CICLO1.md) · [Fase 0](SESSION_2026-12-12_FASE0.md)._

## HANDOFF — CHATGPT CTO

**Projeto:** Delivery Intelligence (nome interno provisório). Repositório privado `MaiconDouglas-dev/TryDrive`.

**Fase atual:** Fase 1 — Core Backend. Ciclo 4 (US-401, US-403, US-404 parcial) concluído localmente no branch
`feat/addresses`. Ciclos 1–3 na `main` com CI verde.

**Objetivo da sessão:** transformar uma lista de endereços colada em linhas estruturadas, com problemas
detectados, duplicidades sinalizadas e a prévia de paradas (várias encomendas no mesmo ponto = uma parada),
medindo a qualidade num dataset rotulado.

**Implementação realizada:**
- **Parser determinístico** (`AddressParser`): id da encomenda, CEP, segmentos rotulados, UF/cidade no fim e
  rua/número/complemento/bairro no começo. Trata número no nome da rua ("R. 7 de Abril, 1078"), `S/N`, caixa baixa
  e formatos de exportação ("Endereço: … | CEP: … | Pedido: …"). Sem separador entre bairro e cidade, não adivinha:
  manda para `unparsed` com `LOW_CONFIDENCE`.
- **Detecção** (`AddressCheck`, `BatchAnalysis`): 11 códigos de problema com severidade (erro bloqueia até ser
  corrigido, aceito ou ignorado; aviso informa). CEP × UF pelas faixas dos Correios. Duplicidade por id de encomenda
  (erro) e por endereço sem id (aviso).
- **Agrupamento em paradas:** rua normalizada + número + CEP (ou cidade/UF), sem complemento. Sem número ou `S/N`
  nunca agrupa. Nada é descartado.
- **Importação:** `POST /api/v1/imports` (colagem, até 500 linhas/50 mil caracteres), `GET /imports/{id}`,
  `PUT /imports/{id}/lines/{lineNo}` com `ACCEPTED`, `FIXED` (campos validados, problemas recalculados) ou
  `IGNORED` (a linha fica guardada). Toda mudança reanalisa o lote. Resposta com estatísticas, `readyToCommit` e
  `stopGroups`. Migração V4 (`import_batch`, `import_line` com campos em colunas e CHECKs).
- **Benchmark (US-403):** dataset de 100 linhas sintéticas em 13 formatos, escrito antes do parser
  (`tests/benchmarks/addresses/generate_synthetic.py`, seed fixa), e teste que mede e grava relatório.

**Arquivos criados:**
- `services/backend/src/main/resources/db/migration/V4__address_imports.sql`
- `addresses/{package-info}`, `addresses/domain/{AddressParser, AddressText, AddressCheck, AddressIssue,
  BatchAnalysis, BrazilianStates, ParsedAddress, FixedAddress, ImportBatch, ImportLine, LineResolution}`,
  `addresses/application/ImportService`, `addresses/infra/ImportBatchRepository`, `addresses/api/ImportController`
- Testes: `addresses/domain/{AddressParserTest, AddressParserBenchmarkTest, BrazilianStatesTest, BatchAnalysisTest}`,
  `addresses/api/ImportIT`; recurso `addresses/synthetic-100.tsv`
- `tests/benchmarks/addresses/generate_synthetic.py`, `docs/research/ADDRESS_PARSING.md`

**Arquivos modificados:** `docs/api/API_CONTRACTS.md`, `docs/architecture/DATA_MODEL.md`, `docs/BACKLOG.md`,
`docs/security/LGPD_REQUIREMENTS.md`, `CHANGELOG.md`, `README.md`, `CLAUDE.md`.

**Decisões técnicas (para revisão):**
1. **Parser por regras, sem IA nem serviço externo:** previsível, testável, sem custo e sem enviar endereços de
   terceiros para fora (LGPD). IA pode entrar depois só como fallback para `LOW_CONFIDENCE`, com autorização.
2. **Não adivinhar bairro/cidade sem separador:** melhor ausente e sinalizado que errado; o CEP basta para localizar.
3. **Parada = mesmo prédio** (complemento fora da chave): apartamentos diferentes são uma parada com N encomendas.
4. **Importação sem rota:** o lote é revisado antes e ligado à rota no commit (ciclo 5). Muda o contrato da Fase 0
   (`/routes/{id}/imports`). Facilita colar a lista antes de decidir a rota do dia.
5. **Campos em colunas, não jsonb:** permite CHECK no banco e evita depender do mapeamento JSON do Hibernate com
   Jackson 3.
6. **CSV (US-402, P1) adiado:** precisa de leitor de CSV (dependência a avaliar) e mapeamento de colunas; o
   pipeline já é extensível por `source`.

**Alternativas consideradas:** libpostal (bom em endereços internacionais, mas exige binário nativo e ~2 GB de
modelo; pesado para o MVP); geocodificador como parser (custo por linha e envio de dados a terceiros); jsonb para
os campos analisados (menos validação no banco).

**MCPs utilizados:** WebSearch + busca web para a tabela de faixas de CEP por UF
([ruacep.com.br](https://www.ruacep.com.br/guias/postais/faixa-de-cep-por-estado/), conferida com o conhecimento
prévio; a página não traz data). Context7 não foi necessário (nenhuma API nova de biblioteca além do `@EntityGraph`
do Spring Data, já conhecido).

**Engenharia reversa:** não aplicada. Os formatos reais de exportação das plataformas (Mercado Livre, Shopee,
Amazon) **não foram observados**; o dataset usa formatos plausíveis. Próximo passo natural: coletar exemplos reais
(com consentimento, anonimizados) com entregadores.

**Testes executados:** `./mvnw -B verify` → **BUILD SUCCESS**, 72 unitários + 48 de integração, 0 falhas.
- **Benchmark (100 linhas):** rua, número, complemento, UF, CEP e id 100%; bairro e cidade 88% (as 12 linhas sem
  separador, todas `LOW_CONFIDENCE`); detecção de problemas com precisão 1,000 e revocação 1,000; 81 paradas
  previstas, igual ao esperado. **Números otimistas** (dataset e parser da mesma autoria).
- Unitários: formatos comuns e rotulados, ids de encomenda, número no nome da rua, `S/N`, CEP malformado, ambiguidade
  bairro/cidade, UF minúscula sem separador, faixas de CEP (incluindo RR dentro de AM, DF/GO em duas faixas),
  agrupamento por prédio, duplicidade, linhas ignoradas.
- `ImportIT` (9): 401; lista colada com 3 encomendas no mesmo prédio → 1 parada com 3; linha sem número bloqueia;
  correção recalcula e libera; aceitar mantém o problema e libera; ignorar duplicata limpa a outra linha e mantém a
  linha no banco; validações de resolução; conflito de versão; limites de tamanho e linha longa; **outro usuário
  recebe 404 em GET e PUT**.
- Bugs achados e corrigidos: `CEP 1301-0000` aceito como válido (achado pelo benchmark);
  `LazyInitializationException` no GET do lote (achado pelo teste de BOLA).
- Logs do build conferidos: nenhum endereço de teste registrado.

**Estado atual:** API com autenticação, perfil, veículos e importação de endereços com revisão. Ainda não há
rotas nem paradas persistidas. Nada commitado no branch `feat/addresses`.

**Problemas encontrados / riscos:**
- Qualidade real do parser desconhecida até ver exportações reais das plataformas.
- `import_line` guarda endereços de destinatários sem expurgo automático ainda (registrado em LGPD_REQUIREMENTS).
- Lotes não têm limite por usuário nem expiração.
- Validação de CEP só contra a UF (sem base de CEP × cidade).

**Decisões pendentes:**
1. Aprovar as decisões 3 (parada = prédio) e 4 (importação sem rota, mudança de contrato).
2. Prazo de retenção dos lotes de importação (sugestão: apagar lotes não usados após 7 dias; usados seguem a
   política de destinatários).
3. Conseguir exemplos reais de listas/etiquetas com entregadores para medir o parser de verdade.
4. Pendentes anteriores: provedor de e-mail (US-204); aceite dos riscos de identity; PUT vs PATCH (ciclo 3).

**Próxima etapa sugerida:** Ciclo 5 — rotas, paradas e encomendas: criar rota (data, veículo, início/fim),
commit do lote de importação em paradas e encomendas, máquina de estados da encomenda com transições validadas e
versões da ordem das paradas (US-404 final, US-501 a US-504).

**Contexto técnico para revisão:** `addresses/domain/AddressParser.java`; `addresses/domain/BatchAnalysis.java`;
`addresses/domain/ImportBatch.java`; `docs/research/ADDRESS_PARSING.md`; `services/backend/target/address-benchmark.md`
(gerado no build); `addresses/api/ImportIT.java`.
