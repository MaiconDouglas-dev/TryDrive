<div align="center">

<img src="docs/assets/brand-mark.svg" alt="Marca provisória do TryDrive" width="96">

# TryDrive

**Copiloto logístico para entregadores autônomos brasileiros**

*Mais entregas. Menos quilômetros. Mais dinheiro no seu bolso.*

[![backend-ci](https://github.com/MaiconDouglas-dev/TryDrive/actions/workflows/backend-ci.yml/badge.svg?branch=main)](https://github.com/MaiconDouglas-dev/TryDrive/actions/workflows/backend-ci.yml)
[![mobile-ci](https://github.com/MaiconDouglas-dev/TryDrive/actions/workflows/mobile-ci.yml/badge.svg?branch=main)](https://github.com/MaiconDouglas-dev/TryDrive/actions/workflows/mobile-ci.yml)

![Java 21](https://img.shields.io/badge/Java-21-111113?logo=openjdk&logoColor=white)
![Spring Boot 4.2](https://img.shields.io/badge/Spring_Boot-4.2-111113?logo=springboot&logoColor=C6F432)
![Flutter 3.50](https://img.shields.io/badge/Flutter-3.50-111113?logo=flutter&logoColor=54C5F8)
![PostgreSQL 18](https://img.shields.io/badge/PostgreSQL-18_+_PostGIS-111113?logo=postgresql&logoColor=white)
![OSRM](https://img.shields.io/badge/OSRM-self--hosted-111113?logo=openstreetmap&logoColor=white)

[Produto](#-o-produto) · [Status](#-onde-estamos) · [Rodar](#-como-rodar) · [Arquitetura](#-arquitetura) · [API](#-api) · [Segurança](#-segurança-e-privacidade) · [Documentação](#-documentação) · [**Histórico**](docs/history/README.md)

</div>

<table align="center">
  <tr>
    <td align="center"><img src="docs/handoff/evidence/ciclo-3.1.3/ios-login-dark.png" alt="Tela de entrar, no tema escuro" width="190"></td>
    <td align="center"><img src="docs/handoff/evidence/ciclo-3.2.1/ios-02-colar-lista.png" alt="Tela de colar uma lista de endereços" width="190"></td>
    <td align="center"><img src="docs/handoff/evidence/ciclo-3.2.1/ios-04-corrigido-pronto.png" alt="Conferência dos endereços, com tudo pronto" width="190"></td>
    <td align="center"><img src="docs/handoff/evidence/ciclo-3.2.1/ios-05-home-recarregada.png" alt="Início com a rota do dia" width="190"></td>
  </tr>
  <tr>
    <td align="center"><sub><b>1. Entrar</b></sub></td>
    <td align="center"><sub><b>2. Colar a lista</b></sub></td>
    <td align="center"><sub><b>3. Conferir</b></sub></td>
    <td align="center"><sub><b>4. Rota do dia</b></sub></td>
  </tr>
</table>

<p align="center"><sub>Telas reais do app no simulador iOS, com dados fictícios.</sub></p>

> [!NOTE]
> "TryDrive" e "Delivery Intelligence" são nomes **provisórios**, assim como a marca. Repositório privado. Ainda não
> existe versão publicada nem ambiente de produção.

---

## 🎯 O produto

Quem faz entrega por conta própria recebe de 20 a 200 encomendas por dia, muitas com endereço incompleto. Perde tempo
digitando e decidindo a ordem, roda quilômetros a mais e paga o combustível do próprio bolso.

O TryDrive transforma essa pilha de encomendas em uma rota:

```mermaid
flowchart LR
  A["📋 Colar, digitar<br/>ou ler etiqueta"] --> B["🔎 Entender e<br/>localizar endereços"]
  B --> C["✅ Conferir<br/>o que é duvidoso"]
  C --> D["📦 Agrupar em<br/>paradas"]
  D --> E["🧭 Calcular a<br/>melhor ordem"]
  E --> F["🚚 Entregar e<br/>recalcular"]
```

**O que já funciona**

| | No app | No servidor |
|---|:---:|:---:|
| Conta com e-mail e senha, sessões por aparelho, exportar dados e excluir conta | ✅ | ✅ |
| Endereços digitados ou colados em lista, com conferência | ✅ | ✅ |
| Leitura de etiquetas pela câmera, uma a uma ou em sequência, processada no próprio aparelho | 🟡 falta testar em celular físico | n/a |
| Localização do endereço no mapa (São Paulo e Campinas) | ✅ | ✅ |
| Várias encomendas do mesmo endereço em uma só parada | ✅ | ✅ |
| Rota do dia: progresso, próxima parada e aviso ao cliente pelo WhatsApp | 🟡 em revisão | ✅ |
| Entrar com Google e Apple; recuperar senha por e-mail | 🔑 falta configurar | 🔑 falta configurar |
| Perfil, veículos e custo por km | ⏳ | ✅ |
| Otimização e reotimização da rota | ⏳ | ✅ |
| Marcar entregas e falhas durante a rota | ⏳ | ✅ |
| Mapa, navegação externa e uso sem internet | ⏳ | ⏳ |

<sub>✅ pronto · 🟡 em validação · 🔑 código pronto, depende de credenciais · ⏳ planejado</sub>

<details>
<summary><b>Para quem é e o que nos diferencia</b></summary>

<br/>

**Público inicial:** entregador autônomo com um veículo. Frotas e transportadoras ficam para a Fase 7.

| Persona | Perfil | Dor principal |
|---|---|---|
| **Carlos** (principal) | Carro, 80 a 130 pacotes por dia, Android intermediário | Tempo de cadastro e endereços ruins |
| **Juliana** | Moto, 40 a 70 entregas por dia, região densa | Estacionar e achar o pacote no baú |
| **Roberto** | Van, 150 a 200 volumes por dia | Carregamento e rotas longas |

**Diferenciais** (hipóteses a validar com entregadores reais):

1. Entende endereço brasileiro de verdade: CEP, "s/n", condomínio, "fundos", lista colada.
2. **Endereço ≠ parada ≠ encomenda.** Nada é descartado em silêncio.
3. Memória privada dos endereços já corrigidos.
4. Transparência: diz quando a rota é aproximada ou viola alguma restrição.
5. Planejado: uso offline na rua, custo da rota em reais e ganho por hora.

**Concorrentes:** Spoke (ex-Circuit), Routin, Geo2, Routal, RotaZapZap e VamAI.
[Análise](docs/research/COMPETITOR_ANALYSIS.md) · [Visão do produto](docs/product/PRODUCT_VISION.md) · [PRD](docs/product/PRD.md)

</details>

<details>
<summary><b>Modelo de negócio</b> (preliminar, sujeito a validação)</summary>

<br/>

| Plano | Preço | Proposta |
|---|---|---|
| **Free** | R$ 0 | Até 20 paradas por rota |
| **Pro** | R$ 19,90/mês | Mais paradas, importação avançada, leitura de etiquetas, financeiro e histórico |
| **Premium** | R$ 34,90/mês | Previsões, copiloto de IA e análises |
| **Passe diário** | a definir | Uso ocasional |

Preços e limites são dados no banco, nunca código. Hoje só o limite de paradas é aplicado, e não há cobrança: pagamentos
entram na Fase 5. Detalhes em [Planos](docs/product/PLANS.md).

</details>

---

## 📍 Onde estamos

**Fase 3, Mobile MVP.** Em revisão: conferência das paradas (3.2.4, primeira parte), com busca, escolha do local e
confirmação ou separação de encomendas. O ajuste do ponto no mapa está pronto no código e falta validar em celular físico.

| Fase | Entrega | Status |
|---|---|:---:|
| **0. Fundação** | Pesquisa, arquitetura, custos e documentação | ✅ |
| **1. Backend** | Contas, veículos, endereços, rotas, entregas e planos | ✅ |
| **2. Motor de rotas** | Mapa viário próprio, geocodificação e otimização | ✅ |
| **3. App** | Aplicativo Flutter para Android e iOS | 🟡 |
| **4. Beta** | Testes de campo e financeiro básico | ⏳ |
| **5. Monetização** | Pagamentos, publicação e página de divulgação | ⏳ |
| **6. Inteligência** | Previsões, estacionamento, copiloto de IA | ⏳ |
| **7. Expansão** | Frotas, equipes, painel web e integrações | ⏳ |

<details>
<summary><b>Ciclos da Fase 3</b></summary>

<br/>

| Ciclo | Entrega | Status |
|---|---|:---:|
| 3.1.1 | Fundação do app | ✅ |
| 3.1.2 | Design system e navegação | ✅ |
| 3.1.3 | Autenticação | ✅ |
| 3.1.4 | Ajustes, segurança e privacidade | ✅ |
| 3.2.1 | Início e entrada de endereços | ✅ |
| 3.2.2 | Leitura de uma etiqueta pela câmera | 🟡 na `main`; faltam a revisão do CTO e o teste em aparelho físico |
| 3.2.3 | Leitura contínua de etiquetas | 🟡 na `main`; falta o teste em aparelho físico |
| 3.2.4 | Revisão e organização das paradas | 🟡 ajuste no mapa implementado; falta validar com o mapa real em aparelho físico |
| 3.3 | Mapas e otimização no app | ⏳ |
| 3.4 | Execução, navegação externa e offline | ⏳ |
| 3.5 | Reotimização no app | ⏳ |
| 3.6 | Desempenho e acessibilidade | ⏳ |
| 3.7 | Auditoria de segurança e privacidade | ⏳ |

</details>

[Roadmap](docs/ROADMAP.md) · [Backlog](docs/BACKLOG.md) · [Histórico de alterações](docs/history/README.md)

---

## 🚀 Como rodar

**Você precisa de:** Java 21, Docker Desktop aberto e, para o app, Flutter 3.50.3 com um emulador Android ou o simulador
iOS. O Maven não precisa ser instalado.

**1. Clonar**

```bash
git clone https://github.com/MaiconDouglas-dev/TryDrive.git
```

**2. Banco de dados** (na raiz do projeto)

```bash
docker compose up -d --wait postgres
```

**3. API**, em `http://localhost:8080`

```bash
cd services/backend && ./mvnw spring-boot:run
```

**4. App**, em outro terminal, a partir da raiz

```bash
cd apps/mobile && flutter pub get
```

| Plataforma | Comando, dentro de `apps/mobile` |
|---|---|
| Emulador Android | `flutter run --dart-define-from-file=config/dev.json` |
| Simulador iOS | `flutter run --dart-define-from-file=config/dev-ios.json` |

**Conferir se está no ar:** [`/actuator/health`](http://localhost:8080/actuator/health) responde `UP`, e a API pode ser
explorada no [Swagger](http://localhost:8080/swagger-ui.html) (só em desenvolvimento).

> [!IMPORTANT]
> Com só esses passos o app abre, cria conta e lê listas, mas **não localiza endereços nem otimiza rotas**. Para isso é
> preciso carregar os dados geográficos, que ficam fora do Git.

<details>
<summary><b>Carregar os dados geográficos</b> (localização e otimização)</summary>

<br/>

| O que | Para quê | Guia |
|---|---|---|
| Base de endereços CNEFE 2022 (IBGE), São Paulo e Campinas | Localizar endereços | [infrastructure/geocoding](infrastructure/geocoding/README.md) |
| Mapa viário OpenStreetMap, Grande SP e Campinas | Distâncias, trajetos e otimização | [infrastructure/routing](infrastructure/routing/README.md) |

Depois de preparar o mapa, suba o motor de rotas:

```bash
docker compose --profile routing up -d osrm
```

</details>

<details>
<summary><b>Variáveis de ambiente</b></summary>

<br/>

Em desenvolvimento os valores padrão já funcionam. Para mudar algum, copie [`.env.example`](.env.example) para `.env`,
que o Git ignora. O `.env` alimenta o Docker Compose; as variáveis do backend são exportadas no shell.

| Variável | Para quê | Produção |
|---|---|:---:|
| `POSTGRES_DB`, `POSTGRES_USER`, `POSTGRES_PASSWORD`, `POSTGRES_HOST_PORT` | Banco local do Docker Compose | n/a |
| `OSRM_HOST_PORT`, `OSRM_DATASET`, `OSRM_MMAP` | Motor de rotas local | n/a |
| `SPRING_PROFILES_ACTIVE` | Perfil do backend (`prod` em produção) | obrigatória |
| `DB_URL`, `DB_USERNAME`, `DB_PASSWORD` | Conexão do backend com o banco | obrigatória |
| `JWT_PRIVATE_KEY_PEM`, `JWT_KEY_ID` | Assinatura dos tokens (RSA de 2048 bits ou mais) | obrigatória |
| `GOOGLE_OAUTH_CLIENT_IDS`, `APPLE_CLIENT_IDS` | Login social; sem elas, o botão não aparece | opcional |
| `PASSWORD_RESET_LINK_BASE` | Link de recuperação de senha | opcional |

Em desenvolvimento, os e-mails de recuperação são gravados em `services/backend/target/dev-mail`; nada é enviado.

</details>

<details>
<summary><b>Portas, como parar e problemas comuns</b></summary>

<br/>

| Porta | Serviço |
|---|---|
| 8080 | API |
| 5433 | PostgreSQL (evita conflito com um Postgres já instalado na 5432) |
| 5000 | OSRM |

Parar o banco mantendo os dados:

```bash
docker compose stop postgres
```

> [!CAUTION]
> `docker compose down -v` apaga o banco de desenvolvimento, inclusive a base de endereços carregada.

| Sintoma | Solução |
|---|---|
| `failed to connect to the docker API` ou testes `*IT` falhando | Abra o Docker Desktop e confira com `docker info` |
| `port is already allocated` | Defina `POSTGRES_HOST_PORT` no `.env` e ajuste `DB_URL` |
| Primeira execução dos testes lenta | Normal: a imagem do PostGIS está sendo construída |
| Sessões caem ao reiniciar a API | Normal em desenvolvimento: sem `JWT_PRIVATE_KEY_PEM`, a chave é temporária |
| `429 RATE_LIMITED` ao testar login | Espere o tempo de `Retry-After` ou reinicie a API |
| Swagger não abre | O perfil `prod` está ativo; use o padrão |
| `flutter: command not found` | `export PATH="$HOME/development/flutter/bin:$PATH"` |

</details>

---

## 🏗 Arquitetura

Um **monólito modular** no servidor e um app Flutter. O motor de rotas e a base de endereços são próprios, sem cobrança
por consulta.

```mermaid
flowchart LR
  subgraph APP["📱 App Flutter"]
    UI["Telas e design system"] --> ST["Estado (Riverpod)"]
    UI --> OCR["OCR no aparelho<br/>ML Kit · Vision"]
    ST --> CLI["Cliente gerado<br/>do contrato OpenAPI"]
  end
  subgraph API["☕ Spring Boot"]
    REST["REST e segurança"] --> MOD["Módulos de negócio"]
    MOD --> OPT["Otimização<br/>OR-Tools e validador"]
    MOD --> GEO["Geocodificação"]
  end
  CLI -->|"HTTPS · JSON"| REST
  MOD --> DB[("PostgreSQL<br/>e PostGIS")]
  GEO --> DB
  OPT --> OSRM["🗺 OSRM<br/>mapa viário próprio"]
```

| Camada | Tecnologias |
|---|---|
| **Backend** | Java 21 · Spring Boot 4.2 · Spring Modulith 2.2 · Flyway · Maven Wrapper |
| **Dados** | PostgreSQL 18 · PostGIS 3.7 |
| **Rotas** | OSRM 26.11 · Google OR-Tools 9.15 |
| **App** | Flutter 3.50 · Riverpod 3 · Dio 5 · go_router · ML Kit (Android) · Vision (iOS) |
| **Qualidade** | JUnit · Testcontainers · GitHub Actions |

**Não usamos** Kubernetes, microsserviços, Redis nem serviços pagos sem aprovação.

<details>
<summary><b>Módulos do backend</b></summary>

<br/>

Cada pasta dentro de `br.dev.deliveryintelligence` é um módulo. O build quebra se um módulo usar partes internas de outro.

| Módulo | Responsabilidade |
|---|---|
| `platform` | Segurança HTTP, erros padronizados e utilidades comuns |
| `identity` | Login, tokens, sessões, recuperação de senha e login social |
| `users` | Perfil e preferências |
| `vehicles` | Veículos, consumo e custo por km |
| `addresses` | Leitura de endereço brasileiro, importação e memória de endereços |
| `geocoding` | Localização de endereços na base CNEFE |
| `routes` | Rotas, paradas, encomendas, versões e execução |
| `routing` | Matriz de distâncias e trajeto pelo OSRM |
| `optimization` | Ordem das paradas, validação e reotimização |
| `subscriptions` | Planos e limites |

</details>

<details>
<summary><b>Estrutura do repositório</b></summary>

<br/>

```text
.
├── apps/mobile/            App Flutter (Android e iOS)
├── services/backend/       API Spring Boot e migrações do banco
├── infrastructure/
│   ├── docker/postgis/     Imagem PostgreSQL + PostGIS
│   ├── geocoding/          Carga da base de endereços (dados fora do Git)
│   └── routing/            Preparação do mapa viário (dados fora do Git)
├── docs/                   Documentação
│   └── history/            Histórico de alterações
├── .github/workflows/      Integração contínua
├── docker-compose.yml      Banco e OSRM de desenvolvimento
├── CHANGELOG.md            Registro técnico
└── CLAUDE.md               Regras para sessões de IA
```

</details>

<details>
<summary><b>Modelo de dados</b> (visão simplificada)</summary>

<br/>

```mermaid
erDiagram
  app_user ||--o{ auth_session : "abre"
  app_user ||--o{ vehicle : "tem"
  app_user ||--o{ subscription : "assina"
  plan ||--o{ subscription : "define"
  app_user ||--o{ import_batch : "importa"
  import_batch ||--o{ import_line : "contém"
  app_user ||--o{ route : "planeja"
  route ||--o{ stop : "tem"
  stop ||--o{ parcel : "agrupa"
  parcel ||--o{ delivery_event : "registra"
  route ||--o{ route_version : "guarda"
  route ||--o{ optimization_run : "otimiza"
```

São 19 migrações (V1 a V19). O esquema só muda por migração Flyway, e uma migração aplicada nunca é editada.
[Modelo completo](docs/architecture/DATA_MODEL.md)

</details>

<details>
<summary><b>Decisões de arquitetura (ADRs)</b></summary>

<br/>

| ADR | Decisão |
|---|---|
| [0001](docs/adr/0001-monolito-modular.md) | Monólito modular com fronteiras verificadas |
| [0002](docs/adr/0002-stack-backend.md) | Java 21, Spring Boot 4 e Maven Wrapper |
| [0003](docs/adr/0003-roteamento-self-hosted.md) | OSRM próprio para distâncias e trajetos |
| [0004](docs/adr/0004-portas-geograficas.md) | Seis responsabilidades geográficas separadas |
| [0005](docs/adr/0005-otimizacao-or-tools.md) | OR-Tools com validador independente |
| [0006](docs/adr/0006-mobile-flutter.md) | Flutter, Riverpod e Drift, pensado para offline |
| [0007](docs/adr/0007-autenticacao.md) | Token curto e renovação rotativa |
| [0008](docs/adr/0008-entitlements.md) | Planos e limites configuráveis |
| [0009](docs/adr/0009-login-social-e-recuperacao.md) | Login social validado no servidor e recuperação de senha |
| [0010](docs/adr/0010-sessoes-revogaveis-e-ciclo-de-vida-da-conta.md) | Sessões revogáveis, exportação e exclusão de conta (falta o aceite do PO) |
| [0011](docs/adr/0011-confirmacao-vinculada-a-versao-revisada.md) | Confirmação da lista só vale para a versão revisada, e a resposta perdida é decidida pelo servidor |

</details>

---

## 🧭 Motor de rotas

O coração do produto. Princípios que não mudam:

- **Distância é pela rua**, nunca em linha reta.
- **Toda rota passa por um validador independente.** Rota aproximada ou inválida nunca é apresentada como ótima.
- **Todo resultado é comparado** com a ordem original e com a regra simples de ir sempre ao ponto mais próximo.
- **Nada é aplicado sozinho.** A pessoa aceita ou recusa a proposta.
- **Reotimizar** mexe só no que falta entregar.

**O que já foi medido** (MacBook M5, São Paulo e Campinas):

| Medida | Resultado |
|---|---|
| Matriz de distâncias para 200 paradas | cerca de 0,6 s |
| 200 endereços, da importação à rota reotimizada | 45 s, sendo 40 s o tempo-limite das duas otimizações |
| Duração da rota contra "ir ao mais próximo", sem horários marcados | 1,1% a 17,7% menor |
| Endereços encontrados, em 12.648 locais de teste | 99% |
| Endereços aceitos sem pedir conferência, na mesma amostra | 54% |

<sub>Medições de laboratório, sem trânsito real; não são promessa de economia em campo.
[Otimização](docs/research/OPTIMIZATION_BENCHMARK.md) · [Ponta a ponta](docs/research/END_TO_END_BENCHMARK.md) · [OSRM](docs/research/OSRM_MEASUREMENTS.md) · [Etiquetas](docs/research/LABEL_OCR_BENCHMARK.md)</sub>

<details>
<summary><b>Por que não usamos a API do Google para as distâncias</b></summary>

<br/>

O número de distâncias cresce ao quadrado: (paradas + 1)². As APIs comerciais cobram por elemento.

| Paradas | Elementos | Custo por otimização¹ | Por usuário/mês² |
|---:|---:|---:|---:|
| 20 | 441 | US$ 2,21 | ~US$ 86 |
| 50 | 2.601 | US$ 13,01 | ~US$ 507 |
| 100 | 10.201 | US$ 51,01 | ~US$ 1.989 |
| 200 | 40.401 | US$ 202,00 | ~US$ 7.878 |

<sub>¹ Google Route Matrix Essentials, US$ 5 por mil, primeira faixa, sem descontos nem cota grátis; pesquisa de
dezembro de 2026. ² 1,5 otimização por dia, 26 dias.</sub>

Com assinatura de R$ 20 a 35 por mês, a conta não fecha. Por isso o motor é próprio, com custo fixo de servidor.
[Modelo de custos](docs/architecture/COST_MODEL.md)

</details>

---

## 🔌 API

REST em `/api/v1`, com JSON e `Authorization: Bearer <token>`. São **52 operações**, e o cliente do app é gerado do
[contrato OpenAPI](docs/api/openapi.json).

| Grupo | O que faz | Caminho |
|---|---|---|
| **Acesso** | Cadastro, login, renovação, senha, Google e Apple | `/auth/*` |
| **Conta** | Sessões, métodos de acesso, exportação e exclusão | `/account/*` |
| **Perfil e planos** | Dados pessoais, plano e limites | `/me` · `/plans` |
| **Veículos** | Cadastro e custo por km | `/vehicles` |
| **Importação** | Enviar lista, corrigir linhas e escolher local | `/imports` |
| **Memória** | Endereços já corrigidos | `/address-memory` |
| **Rotas** | Criar, ordenar, editar paradas e ver versões | `/routes` |
| **Otimização** | Pedir, acompanhar, aplicar ou cancelar | `/routes/{id}/optimizations` |
| **Entregas** | Registrar entrega ou falha | `/parcels/{id}/transitions` |

**Convenções:** datas em UTC · dinheiro em centavos · distância em metros · duração em segundos · erros no padrão
RFC 9457 com código estável. [Contratos detalhados](docs/api/API_CONTRACTS.md)

---

## 🔐 Segurança e privacidade

O sistema lida com dados de **terceiros**, os destinatários. Por isso:

| Proteção | Como |
|---|---|
| **Acesso negado por padrão** | Só ficam abertas as rotas de acesso, a de saúde e, em desenvolvimento, a documentação |
| **Isolamento entre usuários** | Recurso de outra pessoa responde 404; testes automáticos cobrem o acesso cruzado |
| **Senhas e sessões** | Argon2id, token de 15 minutos, renovação rotativa com detecção de reuso e limite de tentativas |
| **Etiquetas** | Foto lida no aparelho e apagada em seguida; nome, documento e telefone são retirados do endereço |
| **Telefone do cliente** | Opcional; fica só no aparelho e é apagado no dia seguinte ou ao sair |
| **Registros** | Sem endereço completo, dado pessoal, token ou senha |
| **Controle da pessoa** | Exportar os dados e excluir a conta pelo app |

> [!WARNING]
> Antes do lançamento ainda são necessários o parecer jurídico sobre a LGPD, a política de retenção e a confirmação da
> licença comercial da base CNEFE.

[Modelo de ameaças](docs/security/THREAT_MODEL.md) · [Privacidade desde o projeto](docs/security/PRIVACY_BY_DESIGN.md) · [LGPD](docs/security/LGPD_REQUIREMENTS.md)

---

## 🧪 Testes e qualidade

| Suíte | Última execução | Comando |
|---|---|---|
| **Backend** | 287 unitários e 227 de integração aprovados; 4 pulados, que exigem o OSRM real | `cd services/backend && ./mvnw verify` |
| **App** | 658 aprovados | `cd apps/mobile && flutter test --exclude-tags backend,golden` |

<sub>Execução local de 28/12/2026, na branch da rota do dia.</sub>

| Workflow | Quando roda |
|---|---|
| [`backend-ci`](.github/workflows/backend-ci.yml) | Mudança no backend ou na imagem do banco |
| [`mobile-ci`](.github/workflows/mobile-ci.yml) | Mudança no app ou no contrato da API |
| [`osrm-real`](.github/workflows/osrm-real.yml) | Só manualmente, com o motor de rotas de verdade |

Os testes usam apenas dados fictícios. Não existe deploy automático. Testes visuais, contra o servidor real e em
simulador estão no [guia do app](apps/mobile/README.md).

---

## 🤝 Como trabalhamos

| Papel | Quem | Responsabilidade |
|---|---|---|
| **Founder e Product Owner** | Maicon | Decide, aprova e autoriza |
| **CTO** | ChatGPT | Planeja a arquitetura e revisa |
| **Engenharia** | Claude | Implementa, testa e documenta |

```mermaid
flowchart LR
  A["Tarefa aprovada"] --> B["Implementar<br/>e testar"] --> C["Docs e linha<br/>no histórico"] --> D["Relatório<br/>para o CTO"] --> E{"PO autoriza?"}
  E -->|sim| F["Merge na main<br/>e CI verde"] --> G["Apagar branch"]
  E -->|ajustar| B
```

- **Só com autorização do PO:** push, merge, gastos, avanço de fase, mudança de arquitetura e operações destrutivas.
- **Commits:** [Conventional Commits](https://www.conventionalcommits.org/pt-br/), pequenos, em branches `feat/`, `fix/` ou `docs/`.
- **Histórico:** toda alteração ganha uma linha em [`docs/history`](docs/history/README.md), na mesma branch.
- **Nunca:** force push, segredos no repositório ou dados reais em desenvolvimento.

Regras completas em [`CLAUDE.md`](CLAUDE.md) · Ferramentas de IA em [MCPs](docs/tooling/MCP_SETUP.md) e [engenharia reversa](docs/research/REVERSE_ENGINEERING.md)

---

## ⚠️ Pendências importantes

| Pendência | Depende de |
|---|---|
| Testar a câmera em celular físico, com etiqueta impressa | PO (aparelho) |
| Provedor de e-mail para recuperar senha | PO |
| Credenciais de login com Google e Apple | PO |
| Licença comercial da base CNEFE | PO e jurídico |
| Retenção de dados e parecer LGPD | PO e jurídico |
| Nome comercial e identidade visual | PO |
| Localização de endereços só cobre São Paulo e Campinas | Expansão futura |
| Memória e servidor para um mapa maior que Grande SP e Campinas | Medição e cotação |

---

## 📚 Documentação

| Área | Documentos |
|---|---|
| **Produto** | [Visão](docs/product/PRODUCT_VISION.md) · [PRD](docs/product/PRD.md) · [Planos](docs/product/PLANS.md) · [Concorrentes](docs/research/COMPETITOR_ANALYSIS.md) |
| **Planejamento** | [Roadmap](docs/ROADMAP.md) · [Backlog](docs/BACKLOG.md) |
| **Histórico** | [Alterações](docs/history/README.md) · [Changelog técnico](CHANGELOG.md) |
| **Arquitetura** | [Visão geral](docs/architecture/ARCHITECTURE.md) · [Dados](docs/architecture/DATA_MODEL.md) · [Otimização](docs/architecture/OPTIMIZATION_PLAN.md) · [Custos](docs/architecture/COST_MODEL.md) · [Integrações](docs/architecture/INTEGRATION_REQUIREMENTS.md) · [ADRs](docs/adr/README.md) |
| **App** | [Guia](apps/mobile/README.md) · [Design system](docs/architecture/DESIGN_SYSTEM.md) · [Plano mobile](docs/architecture/MOBILE_IMPLEMENTATION_PLAN.md) |
| **API** | [Contratos](docs/api/API_CONTRACTS.md) · [OpenAPI](docs/api/openapi.json) |
| **Segurança** | [Ameaças](docs/security/THREAT_MODEL.md) · [Privacidade](docs/security/PRIVACY_BY_DESIGN.md) · [LGPD](docs/security/LGPD_REQUIREMENTS.md) |
| **Pesquisa** | [Endereços](docs/research/ADDRESS_PARSING.md) · [Geocodificação](docs/research/GEOCODING_RESEARCH.md) · [Provedores de mapa](docs/research/MAP_PROVIDERS.md) · [Ambiente](docs/research/ENVIRONMENT_AUDIT.md) |
| **Continuidade** | [Contexto do projeto](docs/handoff/PROJECT_CONTEXT.md) · [Última sessão](docs/handoff/LAST_SESSION.md) · [Fase 1](docs/handoff/PHASE1_REVIEW.md) · [Fase 2](docs/handoff/PHASE2_REVIEW.md) |

<details>
<summary><b>Glossário</b></summary>

<br/>

| Termo | Significado |
|---|---|
| **Encomenda** (*parcel*) | O pacote físico |
| **Parada** (*stop*) | Visita a um endereço; pode ter várias encomendas |
| **Matriz** | Distância e duração entre todos os pares de pontos |
| **Geocodificação** | Transformar endereço em ponto no mapa |
| **Janela de horário** | Intervalo em que a parada pode ser atendida |
| **Entitlement** | Permissão ou limite de um plano |
| **OCR** | Leitura de texto em imagem |
| **OSRM** | Motor de rotas aberto, sobre dados do OpenStreetMap |
| **CNEFE** | Cadastro de endereços do Censo, do IBGE |
| **BOLA** | Falha em que uma pessoa acessa dados de outra trocando o ID |
| **ADR** | Registro de uma decisão de arquitetura |
| **Handoff** | Relatório de fim de ciclo para o CTO revisar |

</details>

---

<div align="center">
<sub>

Dados de mapa © colaboradores do [OpenStreetMap](https://www.openstreetmap.org/copyright) (ODbL) · Endereços: IBGE, Censo Demográfico 2022, CNEFE

Repositório privado, sem licença de uso público.

</sub>
</div>
