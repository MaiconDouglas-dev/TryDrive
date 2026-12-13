# OSRM real — medições (ciclo 2.2)

_2026-12-13 · Mac M5 (arm64), Docker Desktop com **7,9 GB de RAM** e 10 CPUs · OSRM v26.11.0 (imagem arm64 nativa),
perfil `car`, algoritmo MLD · Dados © colaboradores do OpenStreetMap (ODbL), extrato Geofabrik de 12/12/2026._

## Extratos
| Extrato | Origem | Tamanho | Observação |
|---|---|---|---|
| `sudeste-latest.osm.pbf` | Geofabrik (md5 conferido) | 866 MB | download levou 64 min (~225 KB/s do servidor) |
| `sp-campinas.osm.pbf` | recorte com `osmium extract -b -47.25,-24.05,-46.15,-22.75` | 177 MB | Grande SP + Campinas; recorte em 11 s, pico 4,9 GB |

`osmium-tool` 1.18 instalado só num container temporário (pacote 1,1 MB do repositório oficial do Debian 13).

## Pré-processamento (`infrastructure/routing/prepare-osrm.sh`)
| Extrato | Etapa | Tempo | Pico de RAM (cgroup) | Resultado |
|---|---|---|---|---|
| Sudeste | extract | 135 s | **7.599 MB** | **morto por falta de memória (137)** com 7,9 GB no Docker |
| SP + Campinas | extract | 21 s | 1.947 MB | ok |
| SP + Campinas | partition | 4 s | 812 MB | ok |
| SP + Campinas | customize | 2 s | 813 MB | ok |

Disco dos arquivos processados (SP + Campinas): **635 MB**. O Sudeste precisa de mais RAM no Docker (PO vai aumentar para
12 GB) — medição de referência para produção fica pendente.

## Servidor (`osrm-routed`, SP + Campinas)
| Modo | RAM do container | Subida até saudável |
|---|---|---|
| `--mmap=true` (padrão do compose) | ~53 MB (*) | ~5 s |
| `--mmap=false` | ~885 MB | ~5 s |
(*) Com mmap o grafo fica no cache de arquivos do sistema, que não é contado inteiro no container; não é "grátis".

## Latência do `/table` (mediana de 3, pontos aleatórios na cidade de São Paulo, `OsrmContractIT`)
| Paradas (+ partida) | Elementos | mmap: mediana (ms) | RAM: mediana (ms) | Inalcançáveis |
|---|---|---|---|---|
| 10 | 121 | 28 | 28 | 0 |
| 20 | 441 | 48 | 44 | 0 |
| 50 | 2.601 | 127 | 108 | 0 |
| 100 | 10.201 | 276 | 235 | 0 |
| 200 | 40.401 | 635 | 555 | 0 |

Conclusão: a matriz de 200 paradas sai em **menos de 1 s** numa máquina de desenvolvimento, sem custo por elemento
(ADR-0003 confirmada para este volume). Grafo em RAM é ~13% mais rápido; em produção, com RAM dedicada, preferir
`--mmap=false`.

## Validações com o motor real (`OsrmContractIT`, 4 testes, todos verdes)
- Sé → MASP 3,5 km / 6 min e MASP → Sé **4,4 km** / 9 min: **assimetria** real (mãos de direção).
- São Paulo → Campinas 92,9 km / 75 min (sem trânsito, "free-flow").
- `/route` com 3 pontos: 2 trechos, geometria `polyline6`; soma dos trechos = total; 1º trecho = valor da matriz.
- Coordenada no oceano: encaixada a mais de 1 km da via e marcada por `poorlySnapped`.

## Achado: "inalcançável" quase nunca aparece como `null`
O OSRM encaixa cada ponto na via alcançável mais próxima. Pontos sem ligação viária respondem `Ok` com caminho — o que
denuncia o problema é a **distância de encaixe**:
| Ponto | Encaixe |
|---|---|
| Ilha Diana (Santos, acesso só por barco) | 618 m |
| Ilha Barnabé | 2.991 m |
| Mar perto do Guarujá | 248 m |
| Ilha Porchat (ponte) | 6 m |

**Proposta:** encaixe > 300 m ⇒ aviso; > 1.000 m ⇒ `NEEDS_LOCATION` (pino manual) antes de otimizar. O tratamento de
`null`/`NoRoute` continua implementado e testado (servidor falso), para os casos em que o motor devolver.
