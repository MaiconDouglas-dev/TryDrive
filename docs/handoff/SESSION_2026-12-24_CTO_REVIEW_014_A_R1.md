# HANDOFF — CHATGPT CTO · CTO REVIEW 014-A-R1

_Sessão de 2026-12-24 · branch local `fix/decisao-em-duvida`, a partir da `main` em `549933e` · **sem push, PR nem
merge**. A 014-A já está na `main`; a evidência dela está em `SESSION_2026-12-24_CTO_REVIEW_014_A.md`, sem alteração.
Backend, contrato, mapas e dependências não mudaram. A 014-B **não** foi iniciada._

## Resultado (`0760d79`)

Os dois achados se confirmaram no código atual, com testes escritos antes da correção.

**1. Decisão sem resultado.** Com a escolha enviada e a consulta falhando, 12 das 14 ações testadas alteravam o estado
ou enviavam pedidos.
- Editar o texto, colar, trocar linha, digitar, reenviar ou repetir a localização apagava o lote ou a decisão.
- Corrigir ou remover uma linha enviava outra gravação. O destino também podia ser trocado.
- Ler etiqueta e confirmar já estavam bloqueados.
- **Correção:** `draftLocked` (lote possivelmente usado **ou** decisão sem resultado) é a condição única, usada no
  controlador e nas telas. Colar, digitar e ler mostram o motivo e levam à conferência.
- "Conferir de novo" consulta só o mesmo lote, uma vez por toque. Depois vale o estado do servidor, com nova conferência.
- Sair e voltar mantém tudo. Descartar avisa que a última escolha pode ter sido salva. Trocar de conta limpa.

**2. `SNAP_FLAG`.** O aviso ficava preso ao número da linha e passava para o local novo depois de corrigir o endereço ou
de outro aparelho mudar o ponto. Agora fica ligado à escolha que o gerou e some quando ela deixa de valer. Mudar outra
linha não o remove. Linha retirada já saía sem aviso; o teste ficou como proteção.

Arquivos: `address_entry_controller.dart`, `review_screen.dart`, `paste_screen.dart`, `address_form_screen.dart`,
`entry_messages.dart`, `home_screen.dart`, textos e `stop_review_test.dart`.

## Testes

| Regressões novas (26, servidor simulado) | Antes (`549933e`) | Depois |
|---|---|---|
| Decisão em dúvida (20) | 15 falham | 20 passam |
| Aviso de local (6) | 3 falham | 6 passam |

Cobrem resposta perdida antes e depois de gravar, consulta falhando de novo, toque duplo, lote já usado, resposta tardia
de outra conta, contagem de pedidos e corpo do `PUT`.

| Validação final | Resultado |
|---|---|
| Suíte equivalente ao CI (simulação) | **517 aprovados** (eram 491) |
| Imagens de referência | 6 aprovadas |
| Contrato contra o backend local, com OSRM (**execução real**) | 11 aprovados |
| Backend, `./mvnw verify` | 287 unitários e 195 de integração aprovados; 4 pulados (exigem OSRM) |
| Formatação, `flutter analyze` | sem problemas |
| Build debug Android e iOS (simulador) | ✓ / ✓ |
| Aparelho físico | não executado (US-1211) |

As falhas de rede foram simuladas no app; não foram provocadas contra o backend local.

## Pendências e limites

- **Contrato do `SNAP_FLAG`:** o aviso só vem na resposta do `PUT`. Se ela se perder, ou se o ponto for escolhido em
  outro aparelho, o app não tem como avisar. Não há limiar de distância no cliente. Resolver exige o `GET` trazer o aviso.
- **Correção de texto sem resultado** (`pendingCorrection`, 012-R1): não entrou nesta trava. Trocar o texto inteiro ainda
  a descarta e gera outro lote. O anterior não foi confirmado, então não duplica entregas. Fica para decisão do CTO.
- **Memória:** se o sistema encerrar o app durante a dúvida, rascunho e bloqueio somem.
- **US-1218** (confirmação tardia no backend), **US-1211** e **US-1212** seguem abertas. US-1206 parcial até o pino.

## Decisões necessárias

- **CTO:** revisar a 014-A-R1; dizer se a trava deve valer também para correção de texto sem resultado; US-1218.
- **PO:** push e merge; provedor de mapa para a 014-B; aparelho e etiquetas; aceite da ADR-0010.

## Próxima ação

Revisão do CTO. Commits: `0760d79` correções e testes · documentação em seguida.
