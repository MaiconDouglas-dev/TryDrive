# Revisão da Fase 2 — Routing Engine

_2026-12-15 · ciclos 2.1 a 2.5.6 · CTO REVIEWs 002–005 · Branch `feat/cycle-2-5` (commits locais, **sem push**:
aguarda aprovação do PO). Encerramento da fase depende da revisão do CTO e da aprovação do PO._

## 1. O que a Fase 2 entrega (funcional e testado)
| Área | Entrega | Evidência |
|---|---|---|
| Matriz e percurso | OSRM self-hosted (SP + Campinas), `/table`, `/route`, `/nearest`; matriz assimétrica; encaixe na via | `OsrmContractIT` (real), `OSRM_MEASUREMENTS.md` |
| Otimização | OR-Tools 9.15 + baselines, validador independente, objetivo = pontuação do validador, janelas obrigatórias × preferência, travas, inalcançáveis, nunca "ótimo" sem prova | `OrToolsSolverTest`, `OrToolsObjectiveRegressionTest`, `OPTIMIZATION_BENCHMARK.md` |
| Geocodificação | base própria CNEFE 2022 (6,26 M registros, grupos espaciais), candidatos com precisão/confiança/motivos/proveniência, estados distintos para base vazia/fora do ar | `CnefeGeocoderIT` (25), `GEOCODING_RESEARCH.md` §8–9 |
| Importação geográfica | estado por linha, worker em lotes, revisão de candidatos, invalidação ao corrigir endereço | `ImportGeocodingIT` (12) |
| Correção e memória | pino manual validado (cobertura + encaixe 50/150 m), memória privada reaproveitada e apagável | `ImportGeocodingIT` |
| Agrupamento seguro | texto sugere, geografia confirma (imóvel, confiança, entrada, ≤ 30 m) ou o usuário decide; nenhuma encomenda descartada | `ImportGeocodingIT`, `EndToEndBenchmark` |
| API assíncrona | fila PostgreSQL (SKIP LOCKED), 202 + consulta, cancelamento, recuperação, expiração, tentativas, idempotência, limites por plano/abuso, teto global | `OptimizationIT` (14) |
| Reotimização | posição atual, histórico real, destino original, aprovação por restrição + revisão | `OptimizationIT`, `FutureRouteTest` |
| Versionamento | versões imutáveis com métricas/explicação/geometria; aplicação explícita e atômica; obsoleto/inválido nunca aplicado | `OptimizationIT` |
| Segurança | varredura automática de BOLA cobre os 34 endpoints; nada de endereço/coordenada em log | `ApiSecuritySweepIT` |
| Ponta a ponta real | 10–200 endereços, CNEFE + OSRM + OR-Tools, importação → reotimização | `END_TO_END_BENCHMARK.md` |
| Contratos | `API_CONTRACTS.md` + `openapi.json` gerado do código | `OpenApiExportIT` |

**Build:** `./mvnw verify` — 283 testes unitários + 144 de integração, 0 falhas (4 do OSRM real pulados no CI; rodam com
`OSRM_URL`). Ver números finais no handoff.

## 2. Critérios de encerramento (CTO REVIEW 005 §14)
| Critério | Situação |
|---|---|
| Geocodificação integrada à importação | ✅ |
| Revisão de candidatos funcional | ✅ |
| Correção manual pela API | ✅ |
| Memória individual | ✅ |
| Agrupamento seguro | ✅ |
| API assíncrona | ✅ |
| Otimização e reotimização integradas | ✅ |
| Cancelamento seguro | ✅ (efetivo ao fim da fase em curso; OR-Tools não é interrompido no meio) |
| Versionamento consistente | ✅ |
| Restrições obrigatórias preservadas | ✅ (relaxar só com aprovação por restrição + revisão) |
| Varredura BOLA atualizada | ✅ |
| Testes de concorrência | ✅ (pedidos e workers simultâneos) |
| Fluxo de 100 endereços demonstrado | ✅ (100 e 200, dados reais) |
| Benchmarks reproduzíveis | ✅ (sementes fixas, comandos documentados) |
| Maven verify | ✅ |
| Nenhuma despesa/deploy | ✅ |

## 3. Pendências comerciais (bloqueiam produção, não o desenvolvimento)
1. **Licença comercial do CNEFE não confirmada** (possível CC BY-ND) — IBGE ou jurídico.
2. Provedores externos de geocodificação não avaliados (exigem conta/chave/custo — autorização).
3. Provedor de e-mail (reset de senha), valores dos planos pagos, retenção de dados de destinatários (LGPD).
4. Provedor de tiles de mapa para o app (custo/licença).

## 4. Limitações geográficas e técnicas
- Cobertura: **só São Paulo (capital) e Campinas**; o resto vira `OUT_OF_COVERAGE`. Sudeste completo não processado
  (Docker com 8 GB).
- Sem trânsito real; moto roteada como carro; durações rotuladas como estimativa.
- 42% dos endereços **comerciais** da amostra independente caem em revisão (públicos: 22%) — custo de usabilidade.
- Precisão posicional do CNEFE não publicada pelo IBGE; 1,9–5% dos `MATCHED` discordam > 150 m do OSM.
- Janelas das paradas todas obrigatórias (preferência não modelada na parada).
- Limites 50/150 m: falso alarme medido (0,7%/0,1%); capacidade de detecção não medida.

## 5. Requisitos para o beta
- App Mobile MVP (Fase 3) — plano em `docs/architecture/MOBILE_IMPLEMENTATION_PLAN.md`.
- Testes de campo com entregadores reais (consentimento; listas anonimizadas) para medir revisão manual, km e tempo
  reais contra o que eles fazem hoje.
- Infraestrutura de hospedagem (OSRM + Postgres com a base geográfica) e observabilidade (métricas já emitidas:
  `di.optimization.*`, `di.geocoding.*`).
- Decisões do §3.

## 6. Commits da fase (locais, sem push)
`5d4892f` 2.5.1 · `e75ba1f` 2.5.2–2.5.3 · `9f542cb` 2.5.4–2.5.5 · 2.5.6 (este encerramento). Anteriores já na `main`
remota: 2.1 `5ac9257`, 2.2 `6e719dc`, 2.3 `cb41cac`, CTO REVIEW 004 `e0842c0`, 2.4 `891e5f9`.
