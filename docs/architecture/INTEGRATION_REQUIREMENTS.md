# Requisitos para integrar endereços, roteamento e otimização

_2026-12-13 · CTO REVIEW 002, Missão 4 · **Status em 2026-12-15: implementado no ciclo 2.5** (exceto onde indicado) —
ver a tabela "Situação" no fim. Contratos em `docs/api/API_CONTRACTS.md` e `docs/api/openapi.json`._

## 1. Geocodificação (ciclo 2.4)
- Porta `GeocodingPort` (ADR-0004) com adapters intercambiáveis; o domínio não conhece o fornecedor.
- Ordem de resolução: memória do usuário → cache próprio permitido → CEP (validação de cidade/logradouro) →
  provedor externo. Provedor só depois de benchmark (US-606) com endereços sintéticos e aprovação de custo.
- Envia **só o endereço** (rua, número, bairro, cidade, UF, CEP) — nunca id de encomenda, nome ou telefone.
- Cada resultado guarda: provedor, versão/data, coordenada, precisão (telhado, rua, CEP, cidade), confiança, e se veio
  de cache, memória ou correção manual.
- Termos de uso de cada provedor verificados e registrados antes da integração (cache, armazenamento, exibição em mapa
  de outro fornecedor, atribuição). Nominatim público e servidores de demonstração **não** são infraestrutura.

## 2. Níveis de confiança
| Nível | Origem típica | Uso na otimização |
|---|---|---|
| `MANUAL` | pino posicionado pelo entregador | confiável |
| `MEMORY` | correção salva anteriormente pelo mesmo usuário | confiável |
| `ROOFTOP` | número da casa encontrado | confiável |
| `STREET` | rua encontrada, número interpolado ou ausente | aceito, com aviso |
| `POSTAL_CODE` | centroide do CEP | só com aceite explícito |
| `CITY` / `NONE` | centroide da cidade ou falha | **bloqueia**: exige pino manual (`NEEDS_LOCATION`) |
Também bloqueia: distância de encaixe na via acima do limite, CEP × coordenada incoerente. Limites revisados na
CTO REVIEW 003 (hipóteses urbanas: > 50 m sinaliza, > 150 m exige revisão conforme a confiança; ajustáveis por contexto
urbano/rural) — calibração e pesquisa de provedores em `docs/research/GEOCODING_RESEARCH.md`.
O agrupamento textual (ciclo 4) só vira "mesmo local" confirmado (`GEO_CONFIRMED`) quando as coordenadas ficam a
menos de um raio configurável (hipótese 30 m) com precisão de imóvel; caso contrário o grupo vai para revisão do
entregador — nada se junta ou separa em silêncio (detalhes em `docs/research/GEOCODING_RESEARCH.md` §5).

## 3. Correção manual de coordenadas
- O app envia lat/lng do pino; o servidor valida faixa e encaixe na via (OSRM `/nearest` ou `/table`).
- A correção vale para a parada e, se o usuário quiser, vira memória do endereço (abaixo).
- Linha com `NEEDS_LOCATION` passa a poder ser aceita **com** pino manual (hoje só corrigindo ou ignorando).
- Auditoria: quem, quando, coordenada anterior e nova (sem localização em log).

## 4. Cache permitido pelas licenças
- Cache por chave normalizada do endereço, com origem, data e validade **por provedor**, conforme os termos.
- Provedor que proíbe armazenamento: só uso transitório; resultado não alimenta a memória nem o cache.
- Resultados do OSRM próprio (ODbL): cacheáveis; atribuição "© colaboradores do OpenStreetMap" no app.
- Expurgo junto com a política de retenção (item 6 da revisão).

## 5. Memória individual de endereços (US-701)
- Privada por usuário (mesmo isolamento por dono e FKs compostas do ciclo 2.2): pino corrigido, ponto de entrada,
  observações operacionais, recorrência, tempo médio de atendimento.
- Aplicada automaticamente quando uma parada nova casa com a chave normalizada do usuário; o app mostra que veio da
  memória e permite desfazer.
- Compartilhamento entre usuários fica fora (exige moderação, níveis de confiança e privacidade — Fase 6).

## 6. Limites de otimização por usuário
- Entitlements novos (dados, ADR-0008): `optimization.daily_runs`, `optimization.max_time_s`, `route.max_stops` (já
  existe). Valores por plano a definir pelo PO.
- Teto técnico global de execuções simultâneas (CPU) e por usuário (1 em andamento por rota).
- Bloqueio com 403 `ENTITLEMENT_EXCEEDED` ou 409 `OPTIMIZATION_IN_PROGRESS`, sem efeito parcial.

## 7. Processamento assíncrono
- `POST /routes/{id}/optimizations` cria uma execução (`optimization_run`) e responde 202 com o id.
- Fila em banco no MVP (sem broker): worker do próprio monólito pega execuções pendentes com
  `SELECT … FOR UPDATE SKIP LOCKED`; ao reiniciar, execuções "em andamento" antigas voltam para a fila ou falham com
  motivo.
- `GET /routes/{id}/optimizations/{runId}`: estado (`QUEUED`, `RUNNING`, `SUCCEEDED`, `FAILED`, `CANCELLED`), progresso,
  resultado e comparação com as baselines.
- Matriz e resultado ficam na execução para auditoria e benchmark (sem coordenadas em log).

## 8. Concorrência e cancelamento
- **Limites (preparados, CTO REVIEW 004):** `OptimizationConcurrencyLimiter` — no máximo uma otimização por usuário
  e um teto por instância (padrão núcleos − 1); sem vaga ⇒ recusa imediata (429), nunca fila que prende threads.
  Medição: uma resolução ≈ 1 núcleo durante todo o limite de tempo.
- Uma execução ativa por rota (índice único parcial). Nova solicitação com a mesma rota ⇒ 409 ou cancela a anterior
  (decisão de produto).
- A execução guarda a `version` da rota em que se baseou; se a rota mudar durante o cálculo (nova importação, reordem,
  entrega concluída), o resultado **não** é aplicado: fica como "desatualizado" e o app oferece recalcular.
- Cancelamento: `DELETE …/optimizations/{runId}` marca cancelada; o worker interrompe a busca (limite de tempo
  interrompível) e não grava versão.
- Idempotência: `Idempotency-Key` no POST, com impressão do pedido (mesmo mecanismo das transições).

## 9. Versionamento dos resultados
- Resultado aceito vira `RouteVersion(kind = OPTIMIZED | REOPTIMIZED)` imutável com qualidade, objetivo, totais,
  violações, explicação e referência à execução e às baselines.
- Nunca sobrescreve a ordem manual: o usuário escolhe aplicar; a anterior fica no histórico.
- Métricas de cada versão comparáveis entre si (mesma matriz) para medir ganho real em campo.

## Situação (ciclo 2.5, 2026-12-15)
| Requisito | Situação | Onde |
|---|---|---|
| 1. Geocodificação | ✅ base própria CNEFE (São Paulo + Campinas); provedores externos ⏳ (autorização) | `geocoding`, `CnefeGeocoder` |
| 2. Níveis de confiança | ✅ precisão + confiança + motivos + status (`MATCHED`, `NEEDS_REVIEW`, `AMBIGUOUS`…) | `GeocodingResult` |
| 3. Correção manual | ✅ pino validado (cobertura + encaixe 50/150 m configuráveis) e escolha de candidato | `PUT …/location` |
| 4. Cache permitido | ✅ base própria (sem restrição); externos ⏳ | — |
| 5. Memória individual | ✅ privada, reaproveitada, apagável | `address_memory` |
| 6. Limites por usuário | ✅ ativas e diárias por plano, teto da fila e de execução | entitlements + `OptimizationProperties` |
| 7. Assíncrono | ✅ fila PostgreSQL, worker, 202 + consulta | `OptimizationWorker` |
| 8. Concorrência/cancelamento | ✅ 1 ativa por rota/usuário, SKIP LOCKED, advisory locks, cancelamento entre fases | `OptimizationIT` |
| 9. Versionamento | ✅ versão imutável com métricas/detalhes; aplicação explícita e atômica | `route_version`, `apply` |

Limitações: o OR-Tools não é interrompido no meio de uma resolução (o cancelamento vale ao fim da fase; o resultado é
descartado); janelas das paradas são todas obrigatórias (preferência ainda não modelada na parada).
