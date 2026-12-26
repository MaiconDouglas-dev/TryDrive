# HANDOFF — CHATGPT CTO · 014-B.2, ajuste da entrega em mapa real

_Sessão de 2026-12-26 · branch `feat/014-b2-mapa-real`, sobre a `main` em `a2814c7` · **só local**: sem push, PR ou merge.
Servidor, contrato, banco e cliente gerado não mudaram. US$ 0, nenhuma conta criada, só endereços de teste._

## Situação

**Código pronto; o critério de saída da 014-B.2 ainda não foi atendido.** Não há chave da Stadia nem celular físico
conectado. O mapa nativo foi exercitado no emulador Android e no simulador iOS com um **fornecedor sintético local** (ruas
inventadas). Nenhum bloco real da Stadia foi carregado. **A US-1206 continua aberta.**

## O que foi feito (`0f159a6`)

- **Linha certa:** `PlacePoint.appliedTo` confere também o número da linha. O teste falhou no código antigo e passa no novo.
- **Mapa:** `maplibre_gl 0.28.1`, versão fixa. A `maplibre 0.5.0` tinha 4 dias de publicada e mais dependências.
- **Sem chave, nada muda:** `mapSurfaceProvider` é nulo e "Ajustar no mapa" não aparece. A chave vem de
  `config/map.local.json`, fora do Git, e o app a recusa fora de `dev`. No aparelho, ela é extraível.
- **Só carrega ao abrir o ajuste.** O provedor recebe IP, chave e região vista; nunca o texto do endereço ou dados do lote.
  O enquadramento inicial usa o local atual da linha: a região pedida é a vizinhança da entrega.
- **Escolha:** só um toque em área desenhada e de perto. Arrastar e aproximar não escolhem. Toque de longe ou em área vazia é
  recusado com explicação e **desfaz a escolha anterior** (falha achada no emulador: o ponto antigo, fora da tela, seguia
  confirmável).
- **Falhas:** sem rede, chave recusada, estilo inválido e demora (20 s) têm aviso, nova tentativa e Cancelar. Evento atrasado
  de um mapa antigo é ignorado. Perder o mapa exige novo toque. Bloco isolado com erro não derruba o mapa.
- **Resposta perdida:** consulta sem repetir o PUT. Ponto recuperado mostra "Ponto recuperado. Confira o acesso pela rua."
- **Permissões:** o SDK do Android trazia localização e Wi-Fi; foram removidas. O iOS não pede localização.
- **iOS mínimo subiu de 15.0 para 15.5**, exigência do MapLibre.

## Validação

| Verificação | Resultado |
|---|---|
| `flutter analyze` | sem avisos |
| App | 610 testes (eram 595) e 6 goldens, sem internet nem chave |
| Contrato com servidor e OSRM locais | 13 aprovados |
| Builds | APK debug e app do simulador iOS |
| `./mvnw verify` | não executado: o servidor não mudou |

| No mapa nativo, com fornecedor sintético | Emulador Android | Simulador iOS | Celular físico |
|---|:---:|:---:|:---:|
| Segunda de duas entregas ajustada; a primeira intacta no banco | ✅ | ✅ | ❌ |
| Arrastar não escolhe; tocar escolhe | ✅ | só o toque | ❌ |
| Pinça; toque de longe recusado | não testado | ✅ | ❌ |
| Cancelar sem gravar | ✅ | não testado | ❌ |
| Toque duplo em "Usar este ponto": um PUT, uma versão | ✅ | não testado | ❌ |
| Abrir sem rede, chave recusada (401), tentar de novo | ✅ | não testado | ❌ |
| Rede cai com o mapa aberto e volta | ✅ | não testado | ❌ |
| Sair do app e voltar | ✅ | não testado | ❌ |
| Texto 200% e sem animação | ✅ | não testado | ❌ |
| Tema escuro no mapa nativo | ✅ | não testado | ❌ |
| Leitor de tela | não testado | não testado | ❌ |

Tempo até o mapa utilizável: não medido com precisão, e o número com fornecedor local não representaria a Stadia. Consumo
observado: 3 blocos ao abrir no Android, contando o de verificação.

**Registros:** chave só no cabeçalho, em todas as chamadas. Nos logs do app, do servidor e do iOS: sem chave, endereço ou
coordenada. Com o mapa em falha, o SDK do Android registra o número do bloco (sem a URL completa); no iOS, o próprio sistema
registra a URL do bloco, sem a chave. O número indica uma região de cerca de 2 km. As capturas de tela não foram guardadas,
porque mostram endereço.

## Limites

- **Chave por cabeçalho não confirmada com a Stadia.** Está documentada, mas não especificamente para os blocos. Se for
  recusada, o app mostra a falha; a alternativa documentada põe a chave na URL, que iria para o log do iOS.
- O estilo da Stadia responde 200 mesmo com chave inválida. Por isso o app pede um bloco de verificação antes do mapa.
- Leitor de tela não opera o mapa. A alternativa é corrigir o endereço pelo texto.
- Se o app já disse que não dá para confirmar o ponto e ele aparece depois, a linha fica certa, mas sem o aviso de recuperado.
- A tela Privacidade do app ainda não cita o provedor. **Precisa citar antes de o mapa chegar a qualquer usuário.**
- Plano grátis: os termos se contradizem sobre uso comercial (`docs/research/MAP_PROVIDERS.md`). Não usar em piloto.

## Próxima ação

1. PO: criar a conta gratuita na Stadia e pôr a chave em `apps/mobile/config/map.local.json` (nunca em conversa ou no Git).
2. PO: conectar um celular Android com depuração USB. Roteiro e comandos em `apps/mobile/README.md`.
3. CTO: revisar o código; decidir sobre o iOS 15.5.
4. PO: autorizar push e pull request, se quiser o CI antes da validação física.

Piloto, dados reais e 3.3 continuam sem autorização.
