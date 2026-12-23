# TryDrive · Delivery Intelligence

[![backend-ci](https://github.com/MaiconDouglas-dev/TryDrive/actions/workflows/backend-ci.yml/badge.svg)](https://github.com/MaiconDouglas-dev/TryDrive/actions/workflows/backend-ci.yml)
[![mobile-ci](https://github.com/MaiconDouglas-dev/TryDrive/actions/workflows/mobile-ci.yml/badge.svg)](https://github.com/MaiconDouglas-dev/TryDrive/actions/workflows/mobile-ci.yml)

> **Mais entregas. Menos quilômetros. Mais dinheiro no seu bolso.**

Plataforma SaaS de logística inteligente para **entregadores autônomos brasileiros**: um copiloto que
importa endereços, agrupa encomendas em paradas, otimiza a ordem de visita, funciona sem internet durante
a rota, lembra as particularidades de cada endereço e, mais adiante, mostra o lucro real por hora e por quilômetro.

| | |
|---|---|
| **Nome comercial** | Não definido. "Delivery Intelligence" é nome interno provisório; "TryDrive" é o nome do repositório. Nenhum branding é definitivo. |
| **Repositório** | `github.com/MaiconDouglas-dev/TryDrive` (privado) |
| **Pasta local de referência** | `~/Developer/delivery-intelligence` |
| **Fase atual** | **Fase 3 — Mobile MVP**: 3.1.1 ✅ · 3.1.2 ✅ · 3.1.3 ✅ · **3.1.4 (Ajustes, sessões, privacidade, exportação e exclusão de conta) implementado, aguarda revisão do CTO** · Fase 2 aprovada pelo CTO (`docs/handoff/PHASE2_REVIEW.md`) · Fase 1 concluída (`docs/handoff/PHASE1_REVIEW.md`) |
| **Última atualização deste README** | 2026-12-18 — ver [Histórico de alterações](#histórico-de-alterações) |

> ⚠️ **Estado real (2026-12-18):** o **backend** cobre o dia do entregador pela API — cadastro/login, veículos,
> importação com geocodificação (CNEFE, só São Paulo + Campinas), revisão, paradas, otimização assíncrona (OSRM +
> OR-Tools), reotimização, versões e execução das entregas. O **app** (`apps/mobile`) tem a fundação técnica, o
> design system (temas claro/escuro), a splash, a navegação protegida e a conta: entrar, criar conta e recuperar a senha
> funcionam contra o backend local; Google e Apple estão prontos, mas só aparecem com as credenciais (pendência do PO).
> Em **Ajustes** dá para ver a conta, trocar a senha, encerrar sessões de outros aparelhos, escolher tema e app de
> navegação, exportar os próprios dados e excluir a conta de verdade (ciclo 3.1.4).
> A **Home** mostra as rotas de hoje e permite digitar ou colar endereços, conferi-los com o servidor e adicioná-los
> à rota do dia (ciclo 3.2.1, aguarda revisão do CTO).
> Recuperação de senha em produção depende de um provedor de e-mail (hoje responde "indisponível"). Ainda sem mapa, otimização pelo app nem execução das entregas.
> Não há produção: a licença comercial do CNEFE não está confirmada. Contratos: `docs/api/API_CONTRACTS.md` e `docs/api/openapi.json`.

---

## Sumário

- [Histórico de alterações](#histórico-de-alterações) ← **toda mudança no repositório entra aqui**
1. [Visão do produto](#1-visão-do-produto)
2. [Equipe e forma de trabalho](#2-equipe-e-forma-de-trabalho)
3. [Status por fase](#3-status-por-fase)
4. [Stack e versões fixadas](#4-stack-e-versões-fixadas)
5. [Arquitetura](#5-arquitetura)
6. [Estrutura do repositório](#6-estrutura-do-repositório)
7. [Como rodar localmente](#7-como-rodar-localmente)
8. [Configuração e variáveis de ambiente](#8-configuração-e-variáveis-de-ambiente)
9. [Testes](#9-testes)
10. [CI/CD](#10-cicd)
11. [Segurança e LGPD](#11-segurança-e-lgpd)
12. [Modelo de dados](#12-modelo-de-dados)
13. [API](#13-api)
14. [Motor de rotas e otimização](#14-motor-de-rotas-e-otimização)
15. [Custos — a descoberta que molda o produto](#15-custos--a-descoberta-que-molda-o-produto)
16. [Modelo de negócio](#16-modelo-de-negócio)
17. [Decisões de arquitetura (ADRs)](#17-decisões-de-arquitetura-adrs)
18. [Convenções de código e Git](#18-convenções-de-código-e-git)
19. [Ferramentas de IA, MCPs e engenharia reversa](#19-ferramentas-de-ia-mcps-e-engenharia-reversa)
20. [Solução de problemas](#20-solução-de-problemas)
21. [Limitações conhecidas e pendências](#21-limitações-conhecidas-e-pendências)
22. [Índice da documentação](#22-índice-da-documentação)
23. [Glossário](#23-glossário)

---

## Histórico de alterações

**Regra do projeto:** toda alteração que vai para a `main` ganha uma linha nesta tabela **no mesmo commit/branch**
(mais recente no topo): data, ciclo, o que mudou em linguagem simples e os commits. Detalhes técnicos ficam no
[`CHANGELOG.md`](CHANGELOG.md) e nos handoffs em [`docs/handoff/`](docs/handoff/).

| Data | Ciclo | O que mudou | Commits |
|---|---|---|---|
| 2026-12-23 | 012-R1 | Documentação da CTO REVIEW 012-R1: handoff com as reproduções, OCR medido de novo, backlog, roadmap e modelo de ameaças; teste de contrato com dois aparelhos contra o servidor real | `docs: CTO REVIEW 012-R1…` (o hash muda no próprio commit) |
| 2026-12-23 | 012-R1 | Testes: a ordem de leitura das linhas da etiqueta agora é testada sozinha no Android e no iOS, com qualquer ordem de entrada e com a etiqueta girada | `a539ff8` |
| 2026-12-23 | 012-R1 | App: sair do app, da tela ou da conta durante a foto libera a câmera e apaga a foto atrasada, sem atrapalhar a câmera reaberta | `08c5be1` |
| 2026-12-23 | 012-R1 | App: quando outro aparelho muda a mesma linha da lista, o app não mostra mais a sua correção como salva. Mostra os dois valores e a pessoa escolhe qual fica | `554d556` |
| 2026-12-23 | 012-R1 | App: CPF, telefone, e-mail, nome e observação da etiqueta não entram mais no endereço. Trecho que pode ser bairro ou nome vira pergunta antes de adicionar | `47385a1` |
| 2026-12-23 | 3.2.2-R1 | Documentação das correções da leitura de etiqueta: handoff, benchmark repetido, backlog e modelo de ameaças | `261386e` |
| 2026-12-23 | 3.2.2-R1 | App: a leitura de etiqueta não monta mais endereço errado em silêncio (remetente como destino, rua numerada, CEP trocado, nome no bairro), lê formatos comuns em uma linha, pede a câmera uma vez só e apaga fotos esquecidas ao iniciar | `15f0344` |
| 2026-12-18 | 3.2.2 | Documentação da CTO REVIEW 012: handoff com as reproduções da etapa A, benchmark do OCR no aparelho, backlog, roadmap, contratos e modelo de ameaças | `2204da6` |
| 2026-12-18 | 3.2.2 | App: "Ler etiqueta" — câmera e leitura de texto no próprio aparelho (ML Kit no Android, Vision no iOS), foto apagada logo após a leitura, conferência com Adicionar/Editar/Ler novamente; nada é enviado antes de "Verificar endereços" | `401425d` |
| 2026-12-18 | 3.2.1-A | App: a conferência só confirma o que a pessoa revisou (resposta perdida ou conflito consulta o mesmo lote e pede nova conferência), lote vazio mostra estado vazio, paradas contadas certo e rota sumida exige nova escolha | `efeb513` |
| 2026-12-18 | 3.2.1-A | Backend: lote com todas as linhas tiradas não fica pronto nem é associado (`NO_ACTIVE_LINES`) | `1d0d63c` |
| 2026-12-18 | 3.2.1-R1 | Documentação das correções da CTO REVIEW 011-R1: handoff com as reproduções (antes e depois), backlog, roadmap, contratos e modelo de dados | `c570f28` |
| 2026-12-18 | 3.2.1-R1 | O app adiciona endereços sempre à rota que aparece marcada: sem a lista do dia não confirma, e se a rota sumir ou o dia mudar pede nova escolha. Se a criação da rota ficar sem resposta, nada é ligado por suposição e tocar de novo usa a mesma rota. Depois do sucesso os endereços somem do aparelho. "Tentar localizar de novo" envia um pedido por vez. Dá para corrigir ou tirar uma linha na própria conferência, sem criar outra lista | `e1af2a3` |
| 2026-12-18 | 3.2.1-R1 | Servidor: criar rota aceita uma chave por intenção (`Idempotency-Key`), e repetir a chave devolve a mesma rota, mesmo com tentativas simultâneas. Corrigir uma linha da lista aceita o texto da linha, no mesmo lote. Cliente Dart regenerado | `dee6821` |
| 2026-12-18 | 3.2.1 | Documentação do ciclo: handoff da CTO REVIEW 011, capturas reais (Android e iOS) em `docs/handoff/evidence/ciclo-3.2.1/`, roadmap, backlog (EPIC-12), lacuna do autocompletar de CEP no PRD e hashes que faltavam neste histórico | `docs: ciclo 3.2.1…` (o hash muda no próprio commit) |
| 2026-12-18 | 3.2.1 | Testes da Home e da entrada: rotas do dia, virada do dia, troca de conta, colagem, limites, correção, lote bloqueado, falha de localização, confirmação, duplicidade, timeouts, toques repetidos e telas de 320 a 430 pt com texto 2x. Um teste novo roda o fluxo inteiro contra o backend local | `7bbe41f` |
| 2026-12-18 | 3.2.1 | A Home deixa de ser "Sessão ativa": mostra as rotas de hoje com o progresso real, ou "Monte sua rota" quando não há nenhuma. Dá para digitar um endereço ou colar uma lista, conferir antes de enviar, ver o que o servidor reconheceu e localizou e adicionar à rota escolhida (ou criar a rota do dia). Nada é criado só por abrir o app | `35b4de3` |
| 2026-12-17 | 3.2.1 | A lista de rotas (`GET /routes`) passa a trazer o estado e o progresso de cada rota. Assim a Home mostra as rotas do dia sem abrir uma por uma. Cliente Dart regenerado | `a9db0a7` |
| 2026-12-17 | 3.2.1 | ADR-0010 aceita pelo CTO (aceite do PO segue pendente). O item 7 separa a revogação na Apple planejada do comportamento atual, que sempre responde `NOT_CONFIGURED` | `c24b821` |
| 2026-12-17 | 3.1.4 | Testes da resposta elástica dos botões simplificados; corrige a formatação que reprovou o CI do PR #2 | `18eeb10` |
| 2026-12-17 | 3.1.4 | O botão principal responde à pressão e os botões mostram a espera sem perder o texto. Com movimento reduzido, a espera usa um ícone estático. | `744becc` |
| 2026-12-17 | 3.1.4 | O app abre em modo claro para facilitar o uso durante o dia. Em Ajustes → Aparência, é possível escolher Escuro ou Igual ao sistema. O app respeita a opção já salva no aparelho. | `44eceb6` |
| 2026-12-17 | 3.1.4 | Documentação: ADR-0010, contratos, modelo de dados, ameaças, privacidade (exclusão e exportação), design system, plano mobile, capturas reais em `docs/handoff/evidence/ciclo-3.1.4/` e handoff da CTO REVIEW 010 | `ee80024` |
| 2026-12-17 | 3.1.4 | Correção no app: um campo vazio (`null`) vindo do servidor derrubava telas como a de sessões; achado por um teste do app contra o backend real | `3a78209` |
| 2026-12-17 | 3.1.4 | **Tela de Ajustes no app**: conta, troca de senha, sessões por aparelho, métodos de acesso, tema, app de navegação, vibração, privacidade, exportar dados e excluir conta | `805b604` |
| 2026-12-17 | 3.1.4 | Design: bordas de campo mais leves, botão de ação destrutiva, opções e interruptores de lista; em tela estreita o valor desce para baixo do título | `1d202aa` |
| 2026-12-17 | 3.1.4 | Correção de segurança: sair da conta não "volta" na reabertura mesmo se o armazenamento do aparelho falhar | `188400f` |
| 2026-12-17 | 3.1.4 | Contrato da API e cliente do app atualizados para conta e sessões | `7e91249` |
| 2026-12-17 | 3.1.4 | **Conta no backend**: encerrar sessão derruba o acesso na hora, exportação dos dados do titular (sem segredos nem dados de destinatários) e exclusão real da conta com recibo sem e-mail | `3839eef` |
| 2026-12-17 | 3.1.3 | Documentação: contratos, privacidade do login social, configuração pendente (Google, Apple, e-mail, domínio), capturas reais em `docs/handoff/evidence/ciclo-3.1.3/` e handoff da CTO REVIEW 009 | `81a8b8e` |
| 2026-12-17 | 3.1.3 | O início provisório mostra o plano da conta (primeira chamada protegida), o que permite testar a "sessão expirada" de ponta a ponta | `ae8fa6c` |
| 2026-12-17 | 3.1.3 | **Telas de conta no app**: entrar, criar conta (já entra sozinha), esqueci a senha e nova senha; botões Google/Apple só com configuração | `195c263` |
| 2026-12-17 | 3.1.3 | **Login com Google e Apple validado no servidor**: assinatura, emissor, audiência, validade, uso único; e-mail igual não vincula contas sozinho | `2455ceb` |
| 2026-12-17 | 3.1.3 | **Recuperação de senha** no backend: link de uso único por 30 minutos, mesma resposta para qualquer e-mail, encerra as sessões depois da troca | `26dd0b9` |
| 2026-12-17 | 3.1.3 | Correção de segurança: o par de tokens é salvo de uma vez (uma falha no meio não deixa sessão misturada) e respostas de uma conta encerrada não aparecem na conta nova | `c6e68bf` |
| 2026-12-17 | 3.1.2 | Documentação: design system, Privacy by Design, novo cronograma da Fase 3 (OCR e login com Apple/Google no MVP), capturas reais em `docs/handoff/evidence/ciclo-3.1.2/` e handoff da CTO REVIEW 008 | `e5e4f25` |
| 2026-12-17 | 3.1.2 | Ajustes vistos nas capturas reais: indicador de carregamento sempre visível e valor legível nas listas | `b946d3a` |
| 2026-12-17 | 3.1.2 | CI do app formata o design system e pula as imagens de referência (geradas no macOS) | `4308716` |
| 2026-12-17 | 3.1.2 | **Splash nativa** clara/escura no Android e no iOS, abertura sem rede, tela de entrada, navegação protegida (logout limpa o histórico, sessão expirada volta à entrada) | `61015ac` |
| 2026-12-17 | 3.1.2 | **Design system**: cores, tipografia, espaçamentos, temas claro e escuro, 14 componentes, catálogo de desenvolvimento e testes de contraste e de telas de 320 a 430 pt | `291bc54` |
| 2026-12-17 | 3.1.2 | Correção de segurança: depois de sair da conta, uma renovação antiga não traz a sessão de volta, e pedidos de uma conta nunca são repetidos com o login de outra | `c7ddb8c` |
| 2026-12-17 | Processo | Este histórico de alterações no README, preenchido desde o início do projeto, e a regra de mantê-lo a cada mudança | `13c6652` |
| 2026-12-17 | 3.1.1 | App validado no simulador iOS 27.3 (iPhone 18 Pro), sem exceção de segurança de rede (ATS) | `8f24db6` |
| 2026-12-17 | 3.1.1 | Formatação do teste do app contra o backend (o primeiro `mobile-ci` falhou só nisso) | `06bd7d9` |
| 2026-12-17 | 3.1.1 | Encerramento técnico da Fase 2 e início da Fase 3 registrados na documentação; handoff da CTO REVIEW 007 | `0ccd9c8` |
| 2026-12-17 | 3.1.1 | CI do app (`mobile-ci`): análise, formatação, testes e conferência do cliente gerado | `421d5ef` |
| 2026-12-17 | 3.1.1 | **App Flutter criado** (`apps/mobile`): ambientes, sessão com renovação única do login, erros padronizados, log sem dados pessoais, português, tela de diagnóstico; roda no emulador Android | `64c5b1f` |
| 2026-12-17 | 3.1.1 | Contrato da API ajustado para o gerador Dart: campos opcionais aceitam `null`, cabeçalhos tipados | `d0b3847` |
| 2026-12-17 | 3.1.1 | Reenviar o mesmo pedido de otimização depois de a rota mudar devolve o pedido original (antes dava erro 409) | `5cc3b55` |
| 2026-12-17 | 3.1.1 | Contrato OpenAPI fiel ao backend: usuário fora dos parâmetros, status 201/202/204, login Bearer, erros padronizados | `10f9858` |
| 2026-12-16 | 2.5.7 | Handoff, revisão da Fase 2 e contratos do ciclo de endurecimento | `f4f4534`, `3c7c2b1` |
| 2026-12-16 | 2.5.7 | Fila de otimização: tentativas antigas não gravam resultado, cancelar para o OR-Tools de verdade, limite global respeitado com pedidos simultâneos, entradas inválidas dão 400 | `020ced8` |
| 2026-12-16 | 2.5.7 | Memória de endereços sem colisões entre ruas/cidades homônimas; memória duvidosa vira só sugestão | `77001fc` |
| 2026-12-16 | 2.5.7 | Geocodificação com estado de falha definitiva, nova tentativa e proteção contra resultados antigos | `b799faa` |
| 2026-12-16 | 2.5.7 | Mudar partida, destino ou fim da rota invalida propostas de otimização antigas | `fc91086` |
| 2026-12-16 | Processo | Regras permanentes de contexto e economia de tokens no `CLAUDE.md` | `2e94a30`, `f79c26c` |
| 2026-12-15 | 2.5.6 | Teste ponta a ponta real com 10–200 endereços, especificação OpenAPI, plano do app e revisão da Fase 2 | `324daca` |
| 2026-12-15 | 2.5.4–2.5.5 | API assíncrona de otimização (fila no PostgreSQL), cancelamento, reotimização no expediente e versões imutáveis da rota | `9f542cb` |
| 2026-12-15 | 2.5.2–2.5.3 | Geocodificação durante a importação, correção manual do pino, memória privada de endereços e agrupamento seguro de encomendas | `e75ba1f` |
| 2026-12-15 | 2.5.1 | Geocodificador melhor: UF, bairro, números com letra, KM/lote, confiança e origem dos resultados | `5d4892f` |
| 2026-12-15 | 2.4 | Base própria de endereços com o CNEFE do IBGE (São Paulo + Campinas) e geocodificador medido | `891e5f9` |
| 2026-12-15 | 2.3 (CTO 004) | Correções no OR-Tools: duração contada certo, retorno ao depósito na reotimização, liberação de memória nativa | `e0842c0` |
| 2026-12-15 | 2.3 | Otimizador com OR-Tools, validação independente e benchmarks de 10 a 200 paradas | `cb41cac` |
| 2026-12-13 | 2.2 | OSRM real com mapa de SP + Campinas, geometria das rotas e correções da CTO REVIEW 002 | `6e719dc` |
| 2026-12-13 | 2.1 | Matriz de distâncias, adaptador do OSRM, validador de rotas e estratégias de referência | `5ac9257` |
| 2026-12-13 | 1.7 | Segurança: varredura automática de acesso a dados de outros usuários, logs sem dados pessoais, erros padronizados | `af60215` |
| 2026-12-13 | 1.6 | Planos e limites por plano (entitlements) configuráveis | `e894c36` |
| 2026-12-13 | 1.5 | Rotas, paradas, encomendas, versões e execução das entregas | `ec54269` |
| 2026-12-12 | 1.4 | Leitura de endereços brasileiros, detecção de problemas e importação de listas | `9af6b9e` |
| 2026-12-12 | 1.3 | Perfil do entregador e veículos com custo por km | `70f98e0` |
| 2026-12-12 | 1.2 | Cadastro, login, renovação de sessão e limite de tentativas | `2fb2d69` |
| 2026-12-12 | 1.1 | README completo como referência do projeto | `cc5ee23` |
| 2026-12-12 | 0 + 1.1 | Fundação: documentação da Fase 0, ADRs, esqueleto do backend Spring Boot, banco, CI | `b1fc5a2` |

---

## 1. Visão do produto

### Problema
O entregador de last-mile (Mercado Livre, Shopee, Amazon, transportadoras regionais) recebe de 20 a 200
encomendas por dia, muitas com endereço incompleto. Ele perde tempo digitando e decidindo a ordem, roda
quilômetros a mais pagando o combustível do próprio bolso, repete erros em endereços difíceis, não conhece
o próprio lucro e trabalha com sinal de internet instável.

### Público inicial
Entregador autônomo com **um veículo** (moto, carro, utilitário ou van). Pequenas transportadoras, frotas,
farmácias e supermercados ficam para a Fase 7. O MVP **não** é um sistema empresarial.

### Personas
| Persona | Perfil | Dor principal |
|---|---|---|
| **Carlos** (principal) | Carro, 80–130 pacotes/dia, Android intermediário | Tempo de cadastro e endereços ruins |
| **Juliana** | Moto, 40–70 entregas/dia, região densa | Estacionar e achar pacote no baú |
| **Roberto** | Van, 150–200 volumes/dia | Carregamento e rotas longas |

### Diferenciais (hipóteses a validar com usuários reais)
1. Importação tolerante a endereços brasileiros (CEP, "s/n", condomínio, "fundos", lista colada).
2. **Endereço ≠ parada ≠ encomenda**: várias encomendas no mesmo endereço viram uma parada, nada é descartado.
3. Memória privada de endereços (pino corrigido, entrada, observações).
4. Offline-first durante a execução da rota.
5. Transparência: a otimização diz quando o resultado é aproximado ou viola alguma restrição.
6. Custo da rota em R$ e ganho por hora (Beta).
7. Fase 6: Address Intelligence, Predictive Delivery, Smart Parking, Package Intelligence, Financial
   Intelligence e Copiloto de IA.

### Concorrentes mapeados
Spoke (ex-Circuit), Routin, Geo2, Routal, RotaZapZap, VamAI. Resumo público em
[`docs/research/COMPETITOR_ANALYSIS.md`](docs/research/COMPETITOR_ANALYSIS.md). RotaZapZap, VamAI e Routal
ainda não foram pesquisados a fundo.

Detalhes: [`docs/product/PRODUCT_VISION.md`](docs/product/PRODUCT_VISION.md) e [`docs/product/PRD.md`](docs/product/PRD.md).

---

## 2. Equipe e forma de trabalho

| Papel | Quem | Responsabilidade |
|---|---|---|
| Founder / Product Owner | **Maicon** | Decisão final, aprovações, ações externas e despesas |
| CTO / arquiteto | **ChatGPT** | Planejamento, arquitetura, revisão técnica |
| Senior Software Engineer | **Claude (Claude Code)** | Implementação, testes, documentação, segurança |

### Ciclo de trabalho
1. Ler `CLAUDE.md` e `docs/handoff/` (contexto entre sessões).
2. Pegar uma tarefa aprovada do [`docs/BACKLOG.md`](docs/BACKLOG.md).
3. Investigar código, consultar documentação oficial (Context7), definir critérios de aceitação.
4. Implementar em ciclo pequeno e verificável.
5. `./mvnw verify` + revisão.
6. Atualizar documentação, backlog, `CHANGELOG.md` e `docs/handoff/LAST_SESSION.md`.
7. Gerar o relatório **HANDOFF — CHATGPT CTO** (modelo em [`docs/handoff/HANDOFF_TEMPLATE.md`](docs/handoff/HANDOFF_TEMPLATE.md))
   para revisão do CTO.

### O que exige aprovação do PO
Mudança de arquitetura ou regra de negócio, avanço de fase, despesas, serviços pagos, ações externas
(push, publicação, recursos remotos) e qualquer operação destrutiva.

---

## 3. Status por fase

| Fase | Objetivo | Status |
|---|---|---|
| **0 — Discovery & Foundation** | Auditoria, pesquisa, arquitetura, custos, docs | ✅ Concluída (2026-12-12) |
| **1 — Core Backend** | API segura: identidade, usuários, veículos, endereços, entregas, rotas, planos | ✅ Concluída |
| 2 — Routing Engine | OSRM, geocodificação, OR-Tools, benchmarks | 🟡 Em andamento — 2.1 a 2.3 ✅ |
| 3 — Mobile MVP | App Flutter offline-first | 🟡 3.1.1 ✅ · 3.1.2 ✅ · 3.1.3 ✅ · 3.1.4 em revisão |
| 4 — Beta | Testes de campo, OCR, financeiro básico | ⏳ |
| 5 — Monetização | Pagamentos, publicação, landing page | ⏳ |
| 6 — Inteligência | Address/Predictive/Parking/Package/Financial Intelligence, Copiloto IA | ⏳ |
| 7 — Expansão | Frotas, equipes, painel web, integrações | ⏳ |

### Fase 1 — ciclos
| # | Ciclo | Backlog | Status |
|---|---|---|---|
| 1 | Scaffold: Spring Boot, PostGIS, Flyway, segurança base, Testcontainers, CI | US-101 | ✅ |
| 2 | Identity: cadastro, login, refresh rotativo, logout, rate limit | US-201…203, 205 | ✅ (US-204 reset de senha bloqueado: provedor de e-mail) |
| 3 | Perfil e veículos (custo/km) | US-301, 302 | ✅ |
| 4 | Endereços: parser BR, normalização, deduplicação, alertas, importação por colagem | US-401, 403, 404 (prévia) | ✅ (US-402 CSV adiado) |
| 5 | Rotas, paradas, encomendas, commit da importação, máquina de estados, versões | US-404, 501…504 | ✅ |
| 6 | Planos e entitlements | US-901 | ✅ |
| 7 | Testes automáticos de acesso cruzado (BOLA) em todos os endpoints + PII em logs + erros padronizados | US-1001, 1002 | ✅ |

Roadmap completo: [`docs/ROADMAP.md`](docs/ROADMAP.md).

---

## 4. Stack e versões fixadas

Versões conferidas no Maven Central / fontes oficiais em 2026-12-12.

### Backend (em uso)
| Componente | Versão | Observação |
|---|---|---|
| Java | **21 LTS** (Temurin) | ADR-0002 |
| Spring Boot | **4.2.0** | Parent do `pom.xml` |
| Spring Security | 7.x (via Boot) | API stateless |
| Spring Data JPA / Hibernate | via Boot | `ddl-auto=validate` |
| Spring Modulith | **2.2.0** | Verificação de fronteiras entre módulos |
| Flyway | via Boot (`spring-boot-starter-flyway`) | + `flyway-database-postgresql` |
| springdoc-openapi | **3.3.0** | Swagger UI em dev, desligado em `prod` |
| PostgreSQL | **18** | Imagem própria |
| PostGIS | **3.7.0** | Pacote PGDG `postgresql-18-postgis-3` |
| Testcontainers | 2.x (via Boot) | `testcontainers-postgresql` |
| Maven | 3.10.3 via **Maven Wrapper** | Não precisa instalar Maven |

### Planejado (ainda não no código)
| Componente | Versão de referência | Fase |
|---|---|---|
| Google OR-Tools (Java) | 9.15.6755 (tem artefato `darwin-aarch64`) — **não** usar 10.0.0-rc1 | 2 |
| OSRM | v26.11.0 (alternativas: Valhalla 3.9.3, GraphHopper 11.1) | 2 |
| Flutter / Dart | 3.50.3 / 3.14.3 | 3 |
| Riverpod, Dio, Drift, flutter_secure_storage, MapLibre | a fixar via Context7 no scaffold | 3 |
| Google ML Kit (OCR on-device) | a definir | 4 |

**Não usamos:** Kubernetes, microsserviços, Redis (só quando houver necessidade medida), serviços pagos sem aprovação.

---

## 5. Arquitetura

**Monólito modular** (ADR-0001) inspirado em DDD, Clean/Hexagonal e package by feature, adaptado à
complexidade real — sem camadas ou interfaces só para "cumprir padrão".

```mermaid
flowchart LR
  subgraph Mobile["App Flutter (Android primeiro)"]
    UI[UI + Design System] --> ST[Riverpod]
    ST --> LDB[(Drift / SQLite offline)]
    ST --> SQ[Fila de sync idempotente]
    SQ --> HTTP[Dio]
    ST --> NAV[Deep link Google Maps / Waze]
  end
  HTTP -->|HTTPS JSON| API
  subgraph Backend["Spring Boot — monólito modular"]
    API[REST + Spring Security] --> MOD[Módulos de domínio]
    MOD --> PORTS{{Portas}}
  end
  MOD --> PG[(PostgreSQL + PostGIS)]
  PORTS --> GEO[Geocodificação]
  PORTS --> OSRM[OSRM self-hosted]
  PORTS --> ORT[OR-Tools in-process]
  UI --> TILES[Tiles vetoriais]
```

### Módulos do backend
Pacote base: `br.dev.deliveryintelligence`. **Cada subpacote direto é um módulo** verificado pelo Spring Modulith
(`ModularityTests` quebra o build se um módulo usar tipos internos de outro ou se houver ciclo).
Módulos só são criados quando entram em escopo — nada vazio.

| Módulo | Responsabilidade | Status |
|---|---|---|
| `platform` | Segurança HTTP, `CurrentUser`, erros padronizados, UUIDv7, relógio | ✅ |
| `identity` | Credenciais, tokens, sessões (reset de senha pendente) | ✅ ciclo 2 |
| `users` | Perfil e preferências | ✅ ciclo 3 |
| `vehicles` | Veículos, consumo, custo/km | ✅ ciclo 3 |
| `addresses` | Parser BR, normalização, problemas, dedupe, importação (memória de endereços depois) | ✅ ciclo 4 |
| `routes` | Rotas, paradas, encomendas, versões, execução (estados + eventos) | ✅ ciclo 5 |
| `subscriptions` | Planos, entitlements e assinaturas (sem cobrança) | ✅ ciclo 6 |
| `routing` | Portas de matriz e percurso + adapters OSRM `/table` e `/route`, validados no motor real | ✅ 2.1 / 2.2 |
| `optimization` | Problema de 1 veículo, validador (obrigatório × preferência), baselines, OR-Tools 9.15, escolha da melhor válida, rota futura | ✅ 2.1 / 2.3 |
| `geocoding` | `GeocodingPort` + `CnefeGeocoder` sobre o CNEFE 2022 (schema `geo`): candidatos, precisão, confiança, `NEEDS_REVIEW`/`AMBIGUOUS` | ✅ 2.4 (sem API; licença comercial do CNEFE a confirmar) |
| `sync` | Sincronização offline e idempotência | Fase 3 |
| `finance`, `analytics`, `notifications`, `integrations`, `address-intelligence` | — | Fase 4+ |

Estrutura interna de um módulo:
```
<modulo>/
  api/          controllers e DTOs
  application/  casos de uso (transacionais)
  domain/       entidades, value objects, regras, eventos
  infra/        repositórios JPA e adapters externos
```

### Responsabilidades geográficas separadas (ADR-0004)
| Responsabilidade | Onde | Implementação prevista |
|---|---|---|
| Geocodificação | `GeocodingPort` | Memória do usuário → cache → CEP → provedor barato (por benchmark) → Nominatim próprio no futuro |
| Renderização de mapa | Mobile | MapLibre + tiles de provedor a definir |
| Trajeto viário | `RoutingPort` | OSRM `/route` |
| Matriz distância/duração | `DistanceMatrixPort` | OSRM `/table` (assimétrica) |
| Ordem das paradas | `RouteOptimizerPort` | OR-Tools |
| Navegação | Mobile | Deep link para Google Maps / Waze |

Trocar de fornecedor = novo adapter + configuração; o domínio não muda.

Detalhes: [`docs/architecture/ARCHITECTURE.md`](docs/architecture/ARCHITECTURE.md).

---

## 6. Estrutura do repositório

```
.
├── .github/workflows/backend-ci.yml     # CI do backend (GitHub Actions)
├── services/backend/                    # API Spring Boot
│   ├── pom.xml                          # dependências e versões fixadas
│   ├── mvnw, mvnw.cmd, .mvn/            # Maven Wrapper
│   └── src/
│       ├── main/java/br/dev/deliveryintelligence/
│       │   ├── BackendApplication.java
│       │   └── platform/security/SecurityConfiguration.java
│       ├── main/resources/
│       │   ├── application.yml          # configuração padrão (dev)
│       │   ├── application-prod.yml     # perfil de produção
│       │   └── db/migration/            # migrações Flyway (V1__...)
│       └── test/java/br/dev/deliveryintelligence/
│           ├── TestcontainersConfiguration.java   # PostGIS em container para testes
│           ├── TestBackendApplication.java        # rodar a app com Testcontainers
│           ├── ModularityTests.java               # fronteiras entre módulos
│           ├── DatabaseMigrationIT.java           # Flyway + PostGIS
│           └── platform/security/*IT.java         # regras HTTP e perfil prod
├── infrastructure/docker/postgis/Dockerfile   # PostgreSQL 18 + PostGIS 3.7 (amd64 e arm64)
├── docker-compose.yml                   # banco de desenvolvimento
├── docs/                                # toda a documentação (índice na seção 22)
├── CLAUDE.md                            # instruções curtas para sessões de IA
├── CHANGELOG.md
├── .mcp.json                            # MCPs do projeto (sem segredos)
├── .env.example                         # modelo de variáveis de ambiente
└── .gitignore
```

Pastas que **ainda não existem** e serão criadas quando houver conteúdo real: `apps/mobile/` (Fase 3),
`infrastructure/routing/` (Fase 2, dados OSM nunca versionados), `tests/benchmarks/` (Fase 2), `.claude/`
(regras/agentes/skills concretos).

---

## 7. Como rodar localmente

### Pré-requisitos
| Ferramenta | Necessária para | Verificar |
|---|---|---|
| Java 21 | Backend | `java -version` |
| Docker Desktop **rodando** | Banco de dev e testes de integração | `docker info` |
| Git | — | `git --version` |
| Maven | **Não** — o wrapper baixa sozinho | — |
| Flutter | Só na Fase 3 | — |

Ambiente de referência: MacBook Apple M5, 16 GB, macOS 27.3 (auditoria em
[`docs/research/ENVIRONMENT_AUDIT.md`](docs/research/ENVIRONMENT_AUDIT.md)).

### Primeira vez
```bash
git clone https://github.com/MaiconDouglas-dev/TryDrive.git
cd TryDrive
cp .env.example .env        # opcional: valores padrão já funcionam em dev
```

### Rodar os testes (não precisa do compose)
```bash
cd services/backend
./mvnw verify
```
A primeira execução constrói a imagem PostGIS (~1 min); as seguintes reaproveitam o cache.

### Subir banco + aplicação
```bash
docker compose up -d --wait postgres     # Postgres em 127.0.0.1:5433
cd services/backend
./mvnw spring-boot:run                   # API em http://localhost:8080
```

### Alternativa: aplicação com banco em Testcontainers (sem compose)
```bash
cd services/backend
./mvnw spring-boot:test-run
```

### Conferir se está no ar
| URL | Esperado |
|---|---|
| http://localhost:8080/actuator/health | `200` `{"status":"UP"}` |
| http://localhost:8080/swagger-ui.html | Swagger UI (só em dev) |
| http://localhost:8080/v3/api-docs | Documento OpenAPI (só em dev) |
| http://localhost:8080/api/v1/qualquer-coisa | `401` (negar por padrão) |

### Parar
```bash
docker compose stop postgres          # mantém os dados
docker compose down -v                # APAGA o volume do banco de dev
```

### Portas usadas
| Porta | Serviço |
|---|---|
| 8080 | API Spring Boot |
| 5433 | PostgreSQL de dev (host). A 5432 foi evitada porque já existe outro Postgres local na máquina de referência |
| 5000 | OSRM (planejado, Fase 2) |

---

## 8. Configuração e variáveis de ambiente

O arquivo `.env` é **ignorado pelo git**. Use `.env.example` como modelo e nunca commite valores reais.

| Variável | Usada por | Padrão em dev | Produção |
|---|---|---|---|
| `POSTGRES_DB` | compose | `delivery_intelligence` | — |
| `POSTGRES_USER` | compose | `di_app` | — |
| `POSTGRES_PASSWORD` | compose | `change-me-local-only` | — |
| `POSTGRES_HOST_PORT` | compose | `5433` | — |
| `DB_URL` | backend | `jdbc:postgresql://localhost:5433/delivery_intelligence` | **obrigatória** |
| `DB_USERNAME` | backend | `di_app` | **obrigatória** |
| `DB_PASSWORD` | backend | `change-me-local-only` | **obrigatória** |
| `SPRING_PROFILES_ACTIVE` | backend | (vazio = dev) | `prod` |
| `GITHUB_MCP_PAT` | Claude Code (`.mcp.json`) | exportar no shell | — |
| `OSRM_BASE_URL` | backend (Fase 2) | `http://localhost:5000` | a definir |

### Perfis Spring
| Perfil | Arquivo | Diferenças |
|---|---|---|
| padrão (dev) | `application.yml` | Credenciais de dev com padrão, Swagger ligado |
| `prod` | `application-prod.yml` | Credenciais **só** por variável de ambiente, Swagger e `/v3/api-docs` desligados |

### Configurações relevantes já aplicadas
- `spring.jpa.hibernate.ddl-auto=validate` — o schema é exclusivo do Flyway.
- `spring.jpa.open-in-view=false`.
- `spring.mvc.problemdetails.enabled=true` — erros no formato RFC 9457.
- `server.error.include-stacktrace/include-message=never`.
- Actuator expõe apenas `health` e `info`; probes de liveness/readiness ligados.
- Virtual threads habilitadas.
- Hibernate em UTC.

---

## 9. Testes

| Tipo | Padrão de nome | Plugin | Precisa de Docker |
|---|---|---|---|
| Unitários / arquitetura | `*Test`, `*Tests` | surefire | Não |
| Integração | `*IT` | failsafe | Sim (Testcontainers) |

### Testes atuais (8, todos verdes localmente e no CI)
| Classe | O que garante |
|---|---|
| `ModularityTests` | Nenhum módulo acessa internos de outro, sem ciclos |
| `DatabaseMigrationIT` | Flyway V1 aplicada; extensões `postgis` e `citext`; `ST_Distance` geodésica funciona |
| `SecurityConfigurationIT` (4) | Health público e `UP`; OpenAPI público em dev; qualquer outra rota → 401 sem desafio Basic; `/actuator/env` não exposto |
| `ProdProfileIT` (2) | Perfil `prod` não serve `/v3/api-docs`; health continua funcionando |

### Banco nos testes
`TestcontainersConfiguration` constrói a imagem a partir de `infrastructure/docker/postgis/Dockerfile` —
**a mesma** usada no compose e no CI — e injeta a conexão via `@ServiceConnection`.

### Estratégia planejada
Testes de regra de negócio, repositório, segurança (BOLA/IDOR obrigatórios por endpoint), contrato,
geocodificação, otimização (propriedades: todas as paradas visitadas, sem duplicatas, restrições respeitadas,
reotimização preserva concluídas), desempenho (benchmarks 10/20/50/100/200 paradas), sincronização offline e
interface mobile. Dados sempre **sintéticos e reproduzíveis**. Foco em testes significativos, não em porcentagem de cobertura.

---

## 10. CI/CD

Workflow: [`.github/workflows/backend-ci.yml`](.github/workflows/backend-ci.yml)

| Item | Configuração |
|---|---|
| Gatilhos | push em `main` e pull requests que tocam `services/backend/**`, `infrastructure/docker/postgis/**` ou o próprio workflow |
| Runner | `ubuntu-latest`, timeout 20 min |
| Passos | `actions/checkout@v7` → `actions/setup-java@v6` (Temurin 21, cache Maven) → `./mvnw -B -ntp verify` |
| Permissões | `contents: read` |
| Concorrência | cancela execução anterior do mesmo ref |
| Primeira execução | run 49046683371 — ✅ sucesso (commit `b1fc5a2`) |

Deploy: **não existe** e não será feito sem aprovação (Fase 5).

---

## 11. Segurança e LGPD

O sistema vai lidar com dados de **terceiros** (destinatários) e com a **localização** do entregador. Regras
desde o primeiro dia:

### Já implementado
- API stateless, CSRF desligado (tokens Bearer, sem cookies), login por formulário/Basic desligados.
- **Negar por padrão**: só health/info, OpenAPI (dev) e `/error` são públicos.
- 401 sem cabeçalho `WWW-Authenticate` (o navegador não abre janela de login).
- Nenhuma stack trace ou mensagem de exceção nas respostas.
- Actuator mínimo; Swagger desligado em produção.
- Postgres de dev exposto só em `127.0.0.1`.

### Obrigatório nos próximos ciclos
- ✅ Ciclo 2: senhas Argon2id; JWT de 15 min + refresh opaco rotativo com detecção de reuso (ADR-0007); rate limit em `/auth/*`.
- Isolamento por usuário em toda query; recurso de outro usuário responde **404**; testes automáticos de acesso cruzado.
- Rate limiting em autenticação e otimização.
- Logs **sem** endereço completo, nome/telefone de destinatário, tokens ou senhas.
- Nome/telefone do destinatário opcionais e criptografados; anonimização após retenção (sugestão: 30 dias, a validar).
- Nenhuma chave de API paga dentro do app mobile.
- Nada de dados reais em dev/test; nada de PII enviado a IA sem base legal.

Threat model (STRIDE): [`docs/security/THREAT_MODEL.md`](docs/security/THREAT_MODEL.md) ·
Pendências jurídicas: [`docs/security/LGPD_REQUIREMENTS.md`](docs/security/LGPD_REQUIREMENTS.md) (precisa de
avaliação de advogado(a) antes do lançamento).

---

## 12. Modelo de dados

Conceitos centrais:
- **Address** — local normalizado do usuário, com geometria (`geography(Point,4326)`) e confiança.
- **Stop** — visita a um endereço dentro de uma rota; contém **N encomendas**.
- **Parcel** — item físico; o **estado de entrega vive aqui** (o estado da parada é derivado).
- **Route / RouteVersion** — rota do dia e versões imutáveis (manual, otimizada, reotimizada).
- **AddressMemory** — conhecimento privado do entregador sobre um endereço.

```mermaid
erDiagram
  APP_USER ||--o{ VEHICLE : owns
  APP_USER ||--o{ ADDRESS : owns
  APP_USER ||--o{ ROUTE : plans
  ADDRESS ||--o| ADDRESS_MEMORY : enriched_by
  ROUTE ||--o{ STOP : has
  STOP }o--|| ADDRESS : at
  STOP ||--o{ PARCEL : contains
  PARCEL ||--o{ DELIVERY_EVENT : history
  ROUTE ||--o{ ROUTE_VERSION : versions
  ROUTE_VERSION ||--o{ ROUTE_VERSION_STOP : sequence
  PLAN ||--o{ PLAN_ENTITLEMENT : grants
  APP_USER ||--o| SUBSCRIPTION : has
```

### Máquina de estados da encomenda
```
PENDING ─▶ EN_ROUTE ─▶ AT_STOP ─▶ DELIVERED (final)
   │          │           └─▶ FAILED ─▶ PENDING | RESCHEDULED
   │          └─▶ PENDING
   ├─▶ RESCHEDULED ─▶ PENDING
   └─▶ CANCELLED (final)        EN_ROUTE/AT_STOP ─▶ CANCELLED
```
Transição inválida → `409 INVALID_TRANSITION`.

### Estado atual no banco
Apenas a migração `V1__baseline_extensions.sql` (extensões `postgis` e `citext`). As tabelas entram com cada módulo.

Modelo completo, índices, restrições e retenção: [`docs/architecture/DATA_MODEL.md`](docs/architecture/DATA_MODEL.md).

---

## 13. API

Base `/api/v1`, JSON, autenticação `Authorization: Bearer <access>` (exceto `/auth/*`).

Convenções: IDs UUID · datas ISO-8601 UTC · dinheiro em centavos (`*Cents`) · distância em metros (`*M`) ·
duração em segundos (`*S`) · erros RFC 9457 com `code` estável · recurso alheio → 404 · mutações offline
com `Idempotency-Key` · paginação por cursor.

| Grupo | Endpoints principais |
|---|---|
| Auth | ✅ `POST /auth/register`, `/login`, `/refresh`, `/logout`, `/logout-all` · ⏳ `/password/forgot`, `/password/reset` |
| Usuário | ✅ `GET/PUT /me`, `GET /me/entitlements`, `GET /plans` · ⏳ `DELETE /me` |
| Veículos | ✅ `GET/POST /vehicles`, `GET/PUT/DELETE /vehicles/{id}` |
| Rotas | ✅ `POST/GET /routes`, `GET/PUT/DELETE /routes/{id}`, `POST /routes/{id}/imports/{batchId}/commit`, `PUT /routes/{id}/sequence`, `PUT /routes/{id}/stops/{stopId}`, `GET /routes/{id}/versions` |
| Execução | ✅ `POST /parcels/{id}/transitions` · ⏳ `/sync` (Fase 3) |
| Importação | ✅ `POST /imports`, `GET /imports/{id}`, `PUT .../lines/{lineNo}` · ⏳ `POST /routes/{id}/imports/{batchId}/commit`, CSV |
| Otimização | `POST /routes/{id}/optimizations` (assíncrona), `GET .../{runId}`, `GET /routes/{id}/versions` |
| Execução | `POST /parcels/{id}/transitions`, `POST /sync`, `GET /sync/changes` |
| Memória | `GET/PUT /addresses/{id}/memory` |

> Nenhum endpoint de negócio está implementado ainda. Contrato-alvo em
> [`docs/api/API_CONTRACTS.md`](docs/api/API_CONTRACTS.md); o OpenAPI definitivo será gerado pelo springdoc a partir do código.

---

## 14. Motor de rotas e otimização

Componente mais importante do produto (Fase 2).

- **Matriz viária** assimétrica via OSRM self-hosted — **nunca** distância em linha reta como métrica principal
  (linha reta só em pré-agrupamento, sempre rotulada).
- **OR-Tools**: `PATH_CHEAPEST_ARC` + `GUIDED_LOCAL_SEARCH` com limite de tempo configurável.
- **Validador independente do solver**: todas as paradas, nenhuma duplicada, travas e janelas respeitadas.
- **Baseline obrigatório** na mesma matriz: ordem original e vizinho mais próximo.
- Resultado sempre com `quality` ∈ `OPTIMAL | FEASIBLE_APPROXIMATE | INFEASIBLE`, `violations[]` e paradas inalcançáveis.
  **Nunca** apresentar rota inválida ou aproximada como ótima.
- Objetivos: menor distância, menor duração, menor custo (R$), equilíbrio ponderado, prioridade de janelas.
- Restrições progressivas: janelas de horário, tempo de serviço, posições travadas, prioridade, retorno à origem, entregas concluídas.
- Reotimização apenas das paradas restantes, gerando nova versão e explicando o que mudou.
- Benchmarks com 10/20/50/100/200 paradas: tempo, memória, distância, duração, qualidade, violações, comparação
  com baseline. **Nenhum número será publicado sem medição reproduzível.**

Detalhes: [ADR-0003](docs/adr/0003-roteamento-self-hosted.md), [ADR-0005](docs/adr/0005-otimizacao-or-tools.md).

---

## 15. Custos — a descoberta que molda o produto

A matriz de distâncias cresce com **(n+1)²** elementos. APIs comerciais cobram por elemento:

| Paradas | Elementos | Google Route Matrix Essentials (US$ 5/1000)¹ | Por usuário/mês² |
|---|---|---|---|
| 20 | 441 | US$ 2,21 | ~US$ 86 |
| 50 | 2.601 | US$ 13,01 | ~US$ 507 |
| 100 | 10.201 | US$ 51,01 | ~US$ 1.989 |
| 200 | 40.401 | US$ 202,00 | ~US$ 7.878 |

¹ Primeira faixa, sem descontos nem cota grátis; ilustrativo. ² 1,5 otimização/dia × 26 dias.

**Conclusão:** com assinatura de ~R$ 20–35/mês, matriz paga por elemento é inviável. Roteamento precisa ser
**self-hosted** (OSRM sobre OpenStreetMap), com custo fixo de servidor. Geocodificação também precisa de cache,
memória do usuário e provedor barato.

**Proibido como infraestrutura comercial:** servidor público do Nominatim, tiles de `tile.openstreetmap.org` e
qualquer servidor de demonstração.

Ainda falta medir RAM/CPU do OSRM para o Brasil (hipótese: não cabe com folga em 16 GB) e cotar servidores.
Cenários de 100 a 10.000 usuários e fontes com data: [`docs/architecture/COST_MODEL.md`](docs/architecture/COST_MODEL.md).

---

## 16. Modelo de negócio

SaaS freemium — **proposta preliminar, sujeita a validação comercial**:

| Plano | Proposta | Conteúdo |
|---|---|---|
| Free | R$ 0 | ~20 paradas/rota, otimização básica, memória de endereços |
| Pro | R$ 19,90/mês | Mais paradas, importação avançada, OCR, financeiro, histórico |
| Premium | R$ 34,90/mês | Inteligência preditiva, Copiloto IA, análises avançadas |
| Passe diário | a definir | Uso ocasional |

Valores e limites **nunca** ficam no código: são dados em `plan` / `plan_entitlement` (ADR-0008).
Pagamentos só na Fase 5 (avaliar lojas de apps, Stripe, Mercado Pago).

---

## 17. Decisões de arquitetura (ADRs)

Todas **aceitas pelo PO em 2026-12-12**. Índice em [`docs/adr/README.md`](docs/adr/README.md).

| ADR | Decisão |
|---|---|
| [0001](docs/adr/0001-monolito-modular.md) | Monólito modular com fronteiras verificadas |
| [0002](docs/adr/0002-stack-backend.md) | Java 21 + Spring Boot 4.x + Maven Wrapper |
| [0003](docs/adr/0003-roteamento-self-hosted.md) | OSRM self-hosted para matriz e rotas |
| [0004](docs/adr/0004-portas-geograficas.md) | Seis responsabilidades geográficas em portas separadas |
| [0005](docs/adr/0005-otimizacao-or-tools.md) | OR-Tools + validador independente + baseline |
| [0006](docs/adr/0006-mobile-flutter.md) | Flutter + Riverpod + Drift, offline-first |
| [0007](docs/adr/0007-autenticacao.md) | JWT curto + refresh opaco rotativo |
| [0008](docs/adr/0008-entitlements.md) | Planos via entitlements configuráveis |

Nova decisão relevante = novo ADR com status **Proposta** até aprovação.

---

## 18. Convenções de código e Git

### Código
- Package by feature; módulos sem dependência circular; domínio não importa SDK de fornecedor.
- Interfaces só onde há substituição real (portas externas) ou fronteira entre módulos.
- Sem classes, módulos ou telas vazias "para preencher arquitetura".
- DTOs explícitos (nada de bind direto em entidades); validação com Bean Validation.
- Dinheiro em centavos (`long`), distâncias em metros, durações em segundos, horários em UTC.
- Schema só por migração Flyway (`V<n>__descricao.sql`), nunca editar migração já aplicada.
- Consultar a documentação oficial atual (Context7) antes de usar API de biblioteca; nunca inventar APIs ou versões.

### Git
- **Conventional Commits** (`feat:`, `fix:`, `docs:`, `test:`, `refactor:`, `chore:`, `ci:`).
- Branches por funcionalidade: `feat/identity`, `fix/...`, `docs/...`.
- Commits pequenos e coesos; Pull Requests quando aplicável.
- **Nunca** force push, nunca apagar branches/histórico sem autorização; push só com autorização do PO.
- Versionamento semântico a partir da primeira release; histórico em [`CHANGELOG.md`](CHANGELOG.md).

---

## 19. Ferramentas de IA, MCPs e engenharia reversa

### Arquivos de contexto para IA
| Arquivo | Para quê |
|---|---|
| [`CLAUDE.md`](CLAUDE.md) | Regras curtas e comandos para toda sessão do Claude Code |
| [`docs/handoff/PROJECT_CONTEXT.md`](docs/handoff/PROJECT_CONTEXT.md) | Resumo executivo/técnico para iniciar qualquer sessão |
| [`docs/handoff/LAST_SESSION.md`](docs/handoff/LAST_SESSION.md) | Último ciclo + relatório para o CTO |
| `docs/handoff/SESSION_*.md` | Histórico de sessões anteriores |

### MCPs
| MCP | Status | Uso |
|---|---|---|
| Context7 | ✅ | Documentação atual de bibliotecas |
| GitHub (remoto oficial, **somente leitura**) | ⏳ falta token | Repositório, issues, PRs, Actions |
| Playwright | ✅ (escopo de usuário) | Testes web / landing page |
| REA | ✅ | Engenharia reversa (ver abaixo) |
| PostgreSQL | ⏸️ | Fase 1, somente leitura, só banco de dev |
| Figma, Sentry | ⏸️ | Futuro |

**Ativar o GitHub MCP:** criar um *fine-grained token* só para `TryDrive`, com permissões de leitura (Contents,
Issues, Pull requests, Actions, Metadata) e expiração curta; exportar `GITHUB_MCP_PAT` no shell (nunca no
repo); abrir o Claude Code na pasta do projeto e aprovar o servidor `github`. Detalhes em
[`docs/tooling/MCP_SETUP.md`](docs/tooling/MCP_SETUP.md).

### Engenharia reversa
O recurso instalado é o **REA — Reverse Engineer Anything** (`rea-agents` 6.8.0, MIT, MCP + skill
`reverse-engineer-anything`). Uso **ético e legal** neste projeto:
- Auditar o **nosso próprio** APK/build (segredos vazados, permissões, assinatura) antes do Beta.
- Inspecionar o SQLite local do nosso app e comparar versões.
- Observar apenas páginas **públicas** de concorrentes, sem login.
- **Não** descompilar apps de terceiros, não capturar APIs privadas, não extrair credenciais, não copiar código.

Método adotado: toda conclusão separa **observado / inferido / desconhecido** e aponta para evidência reproduzível.
Detalhes: [`docs/research/REVERSE_ENGINEERING.md`](docs/research/REVERSE_ENGINEERING.md).

---

## 20. Solução de problemas

| Sintoma | Causa provável | Solução |
|---|---|---|
| `Bind for 0.0.0.0:5432 failed: port is already allocated` | Outro Postgres local | O projeto já usa **5433**; se ainda colidir, defina `POSTGRES_HOST_PORT` no `.env` e ajuste `DB_URL` |
| `failed to connect to the docker API` | Docker Desktop parado | Abra o Docker Desktop e confira com `docker info` |
| Testes `*IT` falham com erro do Testcontainers | Docker indisponível | Mesmo caso acima |
| Primeira execução de testes lenta (~1 min) | Construção da imagem PostGIS | Normal; as seguintes usam cache |
| Log: `Nenhuma chave JWT configurada: usando chave efêmera` | Dev sem `JWT_PRIVATE_KEY_PEM` | Normal em dev; tokens perdem validade ao reiniciar. Em `prod` a app não sobe sem a chave |
| `429 RATE_LIMITED` em testes manuais | Limite de `/auth/*` (30/min por IP, 5 falhas/15 min por conta) | Espere o `Retry-After` ou reinicie a app (contadores em memória) |
| `CREATE EXTENSION postgis` falha em servidor | Usuário sem privilégio | Criar extensões com papel administrativo; app usa papel comum |
| `/v3/api-docs` dá 4xx | Perfil `prod` ativo | Esperado; use o perfil padrão em dev |
| Postgres lento no Mac | Imagem amd64 emulada | Use a imagem do projeto (`infrastructure/docker/postgis`), nativa em arm64 |

---

## 21. Limitações conhecidas e pendências

| Item | Responsável |
|---|---|
| Token do GitHub MCP | PO |
| Confirmar se o REA é o "repositório de engenharia reversa" esperado | PO |
| Política de retenção de dados de destinatários e parecer LGPD | PO + jurídico |
| Pesquisa de RotaZapZap, VamAI, Routal e entrevistas com entregadores | Backlog F0-05/F0-06 |
| Medir requisitos do OSRM para o Brasil e cotar servidores | Fase 2 |
| Verificar termos de ViaCEP/BrasilAPI e de cache de provedores | Fase 2 |
| Playwright MCP usa `@latest` (não fixado) | Fixar quando houver uso |
| Flutter não instalado na máquina de referência | Fase 3 |
| Nome comercial e identidade visual | PO |

---

## 22. Índice da documentação

| Área | Documento |
|---|---|
| Produto | [Visão](docs/product/PRODUCT_VISION.md) · [PRD](docs/product/PRD.md) |
| Arquitetura | [Arquitetura](docs/architecture/ARCHITECTURE.md) · [Modelo de dados](docs/architecture/DATA_MODEL.md) · [Custos](docs/architecture/COST_MODEL.md) |
| API | [Contratos](docs/api/API_CONTRACTS.md) |
| Decisões | [ADRs](docs/adr/README.md) |
| Segurança | [Threat model](docs/security/THREAT_MODEL.md) · [LGPD](docs/security/LGPD_REQUIREMENTS.md) |
| Pesquisa | [Concorrentes](docs/research/COMPETITOR_ANALYSIS.md) · [Engenharia reversa](docs/research/REVERSE_ENGINEERING.md) · [Auditoria do ambiente](docs/research/ENVIRONMENT_AUDIT.md) |
| Ferramentas | [MCPs](docs/tooling/MCP_SETUP.md) |
| Planejamento | [Roadmap](docs/ROADMAP.md) · [Backlog](docs/BACKLOG.md) · [Changelog](CHANGELOG.md) |
| Handoff | [Contexto](docs/handoff/PROJECT_CONTEXT.md) · [Última sessão](docs/handoff/LAST_SESSION.md) · [Modelo de relatório](docs/handoff/HANDOFF_TEMPLATE.md) |

---

## 23. Glossário

| Termo | Significado |
|---|---|
| **Parada (stop)** | Uma visita a um endereço dentro da rota; pode ter várias encomendas |
| **Encomenda (parcel)** | Pacote físico com identificador da plataforma |
| **Matriz** | Tabela de distância/duração entre todos os pares de pontos; (n+1)² elementos |
| **TSP / VRP / VRPTW** | Problema do caixeiro-viajante / roteamento de veículos / com janelas de tempo |
| **Baseline** | Estratégia de referência (ordem original, vizinho mais próximo) para medir ganho real |
| **Janela de horário** | Intervalo em que a parada pode ser atendida |
| **Entrega frustrada** | Tentativa sem sucesso (ausente, fechado, endereço não encontrado) |
| **Entitlement** | Permissão/limite configurável de um plano (ex.: `route.max_stops`) |
| **BOLA / IDOR** | Acessar recurso de outro usuário trocando o ID — principal risco de API |
| **Porta / adapter** | Interface do domínio para um serviço externo / implementação concreta para um fornecedor |
| **Módulo (Modulith)** | Subpacote direto de `br.dev.deliveryintelligence` com fronteira verificada em teste |
| **Handoff** | Relatório de fim de ciclo para o CTO (ChatGPT) revisar |
| **ADR** | Architecture Decision Record — registro de decisão com contexto e consequências |
| **OSRM** | Open Source Routing Machine — motor de rotas sobre OpenStreetMap |
| **ODbL** | Licença dos dados do OpenStreetMap (exige atribuição) |
