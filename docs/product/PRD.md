# PRD — Delivery Intelligence (MVP)

_Versão 0.1 · 2026-12-12 · Status: rascunho para aprovação_

## 1. Personas
**P1 — Carlos, entregador de carro (principal).** 34 anos, Fiat Uno/Strada, 80–130 pacotes/dia de
Mercado Livre e Shopee. Android intermediário, plano de dados limitado. Dor: tempo de cadastro e
endereços ruins.
**P2 — Juliana, motoboy.** 25 anos, 40–70 entregas/dia, região densa. Dor: estacionar, achar pacote no baú.
**P3 — Roberto, van/utilitário de transportadora regional.** 150–200 volumes/dia. Dor: carregamento e
ordem de carga, rotas longas.

## 2. Escopo do MVP (Fases 1–3)
Incluído: conta e sessão; perfil/preferências; veículos; importação manual, colagem e CSV; revisão
de endereços com alertas; agrupamento em paradas; planejamento (início, fim, retorno, prioridade,
travar posição, janela de horário); otimização via OR-Tools + matriz viária self-hosted; execução
com estados; abrir navegação no Google Maps/Waze; memória privada de endereços; offline da rota atual
com sincronização; entitlements de plano (sem pagamento).

Fora do MVP: ~~OCR~~ (entrou no MVP por decisão do PO em 2026-12-17, ciclos 3.2.2–3.2.3; também login com Apple e Google), XLSX/PDF/áudio, pagamentos, IA generativa, colaboração de endereços, múltiplos
veículos/equipes, navegação turn-by-turn própria, mapas offline, roteamento específico para moto.

## 3. Requisitos funcionais
### RF-01 Autenticação
- RF-01.1 Cadastro com e-mail + senha (Argon2id/bcrypt via Spring Security); verificação de e-mail.
- RF-01.2 Login devolve access token curto (JWT, ~15 min) + refresh token opaco rotativo (~30 dias).
- RF-01.3 Logout revoga o refresh token; "sair de todos os dispositivos" revoga a família.
- RF-01.4 Recuperação de senha por token de uso único, expiração curta, resposta idêntica para e-mail inexistente.
- RF-01.5 Reuso de refresh token revogado ⇒ revogar toda a família (detecção de roubo).
### RF-02 Perfil e preferências
Nome, cidade-base, plataformas com que trabalha, unidade/idioma, app de navegação preferido, tema.
### RF-03 Veículos
Tipo (MOTORCYCLE, CAR, UTILITY, VAN, OTHER), consumo médio (km/l ou km/kWh), combustível, preço do
combustível, custo/km estimado (calculado e sobrescrevível), capacidade (volume/peso opcionais).
Perfil de roteamento de moto **não** será diferenciado até haver dados adequados (usa perfil `car`, avisado).
### RF-04 Importação de endereços
- RF-04.1 Entrada manual com autocompletar de CEP. _(3.2.1: entrada manual pronta; **autocompletar pendente** — nenhuma fonte de CEP aprovada; o app pede o CEP completo e não envia dados a terceiros. US-1205.)_
- RF-04.2 Colagem de lista (uma linha por endereço; heurística de separação).
- RF-04.3 CSV com mapeamento de colunas e pré-visualização.
- RF-04.4 Parser extrai: logradouro, número, complemento, bairro, cidade, UF, CEP, id da encomenda.
- RF-04.5 Detecção: duplicados, incompletos, CEP incompatível com cidade/logradouro, ambiguidades,
  geocodificação de baixa confiança — cada item recebe `issues[]` e precisa de revisão ou aceite explícito.
- RF-04.6 Encomendas para o mesmo endereço normalizado viram **uma parada com N encomendas**;
  nada é descartado.
- RF-04.7 Pipeline de importação é extensível por `ImportSource` (XLSX, PDF, OCR, áudio, share intent depois).
### RF-05 Planejamento de rota
Ponto de partida (endereço ou GPS com permissão), ponto final ou retorno à origem, paradas, mapa,
reordenação manual, otimização automática, prioridade, travar posição, janela de horário, tempo de
serviço por parada (padrão configurável).
### RF-06 Otimização
- Objetivos: menor distância, menor duração, menor custo (R$), equilíbrio ponderado; janelas priorizadas.
- Entrada: matrizes assimétricas de distância/duração; pares inalcançáveis marcados.
- Saída: sequência, totais, `quality` ∈ {OPTIMAL, FEASIBLE_APPROXIMATE, INFEASIBLE}, `violations[]`,
  tempo gasto, estratégia, comparação com ordem original/vizinho mais próximo.
- Limite de tempo configurável; nunca devolve rota inválida como ótima.
- Reotimização apenas das paradas restantes, preservando concluídas e travadas; cria nova versão.
### RF-07 Execução
Próxima parada, endereço, encomendas, ETA, distância, observações, progresso. Ações: iniciar
deslocamento, cheguei, entregue, frustrada (motivo), reagendar, cancelar. Botão "Navegar" abre
Google Maps / Waze por deep link oficial.
### RF-08 Memória de endereços
Corrigir pino, salvar ponto de entrada, observações operacionais, marcar recorrente; exibida
automaticamente quando a parada casa com um endereço memorizado. Privada por usuário.
### RF-09 Offline
Rota atual, paradas, encomendas, status e notas persistidos localmente; ações offline entram em fila
idempotente e sincronizam ao reconectar.
### RF-10 Planos e limites
Entitlements configuráveis (ex.: `route.max_stops`, `import.csv`, `history.days`). Bloqueio com
mensagem clara. Sem cobrança no MVP.

## 4. Máquina de estados da parada/entrega
```
PENDING ──start──▶ EN_ROUTE ──arrive──▶ AT_STOP ──deliver──▶ DELIVERED (final)
   │                  │                    └──fail(reason)──▶ FAILED
   │                  └──back──▶ PENDING
   ├──reschedule──▶ RESCHEDULED ──reactivate──▶ PENDING
   └──cancel──▶ CANCELLED (final)
FAILED ──retry──▶ PENDING          FAILED ──reschedule──▶ RESCHEDULED
EN_ROUTE/AT_STOP ──cancel──▶ CANCELLED
```
Estado é por **encomenda**; o estado da parada é derivado (todas entregues ⇒ concluída; parcial é
visível). Transição inválida ⇒ HTTP 409 com código `INVALID_TRANSITION`. Toda transição gera evento
com timestamp do dispositivo e do servidor.

## 5. Requisitos não funcionais
| ID | Requisito | Meta inicial (a validar em benchmark) |
|---|---|---|
| RNF-01 | Otimização 100 paradas | p95 ≤ 10 s incluindo matriz (hipótese) |
| RNF-02 | Otimização 200 paradas | p95 ≤ 30 s, com resultado aproximado identificado |
| RNF-03 | API CRUD | p95 ≤ 300 ms |
| RNF-04 | Offline | 100% das ações de execução funcionam sem rede |
| RNF-05 | Segurança | OWASP ASVS L2 como referência; testes de BOLA por endpoint |
| RNF-06 | Privacidade | Retenção configurável de dados de destinatários; exclusão de conta |
| RNF-07 | Custo | Custo variável por assinante < 20% da receita (hipótese de negócio) |
| RNF-08 | Acessibilidade | Contraste AA, alvos ≥ 48 dp, modo claro/escuro, legível sob sol |
| RNF-09 | Dispositivo | Android 8+ intermediário; dados móveis mínimos |

## 6. Casos de uso principais
- UC-01 Criar rota a partir de lista colada → revisar → otimizar → executar.
- UC-02 Encomenda frustrada no meio da rota → reotimizar restantes.
- UC-03 Sem sinal → marcar entregas → sincronizar ao reconectar.
- UC-04 Corrigir pino de endereço difícil → aparecer na próxima rota.
- UC-05 Usuário Free tenta 35 paradas → aviso de limite (sem cobrança).

## 7. Critérios de aceitação (seleção — completos no BACKLOG)
- Dado 3 encomendas no mesmo endereço normalizado, a importação cria 1 parada com 3 encomendas.
- Dado um CEP de outra cidade, a linha recebe `CEP_CITY_MISMATCH` e não é otimizada sem aceite.
- Dada uma matriz com par inalcançável, a resposta tem `quality=INFEASIBLE` ou exclui a parada com
  violação explícita — nunca `OPTIMAL`.
- Reotimizar após 10 entregas mantém as 10 na mesma posição e status.
- Usuário A recebe 404 ao acessar rota de B (não 403, para não vazar existência).
- Ação offline repetida (mesma `Idempotency-Key`) não gera transição duplicada.

## 8. Funcionalidades futuras
OCR de etiquetas (ML Kit on-device), XLSX/PDF, áudio, share intent, integrações oficiais com
plataformas, Smart Parking, Package Intelligence, Predictive Delivery, Financial Intelligence,
Copiloto IA, colaboração moderada de endereços, painel web, frotas.

## 9. Telas essenciais do MVP
Login/Cadastro · Home (rota do dia) · Nova rota (importar) · Revisão de endereços · Mapa/Resultado
da otimização · Execução (próxima parada) · Detalhe da parada · Veículos · Configurações.
Adiadas: Onboarding rico, Histórico, Financeiro, Planos, Copiloto.
