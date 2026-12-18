import 'package:delivery_intelligence/core/session/token_store.dart';
import 'package:delivery_intelligence/features/address_entry/application/address_entry_controller.dart';
import 'package:delivery_intelligence/features/routes/application/home_providers.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/app_harness.dart';
import '../../support/fake_adapter.dart';
import '../../support/fake_delivery_backend.dart';

/// Casos de borda da conferência (CTO REVIEW 012, etapa A): o lote confirmado é o que a pessoa revisou, lote vazio
/// não vira rota, contagens corretas e destino invalidado exige nova escolha. Dados sintéticos.
void main() {
  late FakeDeliveryBackend backend;
  late InMemoryTokenStore store;

  setUp(() => backend = FakeDeliveryBackend());

  Future<FakeAdapter> pumpHome(WidgetTester tester) => pumpApp(
    tester,
    store: store = InMemoryTokenStore(testTokens),
    overrides: [clockProvider.overrideWithValue(() => DateTime(2026, 12, 17, 10))],
    server: backend.handle,
  );

  ProviderContainer container(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
  AddressEntryState entry(WidgetTester tester) => container(tester).read(addressEntryProvider);
  Iterable<RequestOptions> calls(FakeAdapter server, String method, String path) =>
      server.requests.where((r) => r.method == method && r.path == path);
  Iterable<RequestOptions> commits(FakeAdapter server) => server.requests.where((r) => r.path.endsWith('/commit'));
  Iterable<RequestOptions> puts(FakeAdapter server) => server.requests.where((r) => r.method == 'PUT');

  Future<void> reveal(WidgetTester tester, Finder finder) async {
    final list = find.descendant(of: find.byType(ListView).last, matching: find.byType(Scrollable)).first;
    final position = tester.state<ScrollableState>(list).position;
    position.jumpTo(position.minScrollExtent);
    await tester.pump();
    while (finder.evaluate().isEmpty && position.pixels < position.maxScrollExtent) {
      position.jumpTo((position.pixels + 150).clamp(0, position.maxScrollExtent));
      await tester.pump();
    }
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await reveal(tester, find.text(text).last);
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  Future<void> settle(WidgetTester tester, {int seconds = 2}) async {
    for (var i = 0; i < seconds * 4; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    await tester.pumpAndSettle();
  }

  Future<void> pasteAndVerify(WidgetTester tester, String text) async {
    if (find.text('Adicionar parada').evaluate().isNotEmpty) {
      await tester.tap(find.text('Adicionar parada'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(MenuItemButton, 'Colar lista'));
      await tester.pumpAndSettle();
    } else {
      await tapText(tester, 'Colar lista');
    }
    await tester.enterText(find.byType(TextField), text);
    await tester.pumpAndSettle();
    await tapText(tester, 'Conferir endereços');
    await reveal(tester, find.text('Verificar endereços'));
    await tester.tap(find.text('Verificar endereços'));
    await settle(tester);
  }

  /// Botão de confirmação presente (qualquer rótulo) e habilitado?
  bool confirmEnabled(WidgetTester tester) {
    for (final label in ['Criar rota e adicionar', 'Adicionar à rota']) {
      final text = find.text(label);
      if (text.evaluate().isEmpty) {
        continue;
      }
      final button = find.ancestor(of: text.last, matching: find.byWidgetPredicate((w) => w is ButtonStyleButton));
      if (tester.widget<ButtonStyleButton>(button.first).onPressed != null) {
        return true;
      }
    }
    return false;
  }

  Future<void> editLine(WidgetTester tester, String line, {String? to}) async {
    await tapText(tester, line);
    if (to == null) {
      await tester.tap(find.text('Remover'));
    } else {
      await tester.enterText(find.byType(TextField).last, to);
      await tester.tap(find.text('Salvar'));
    }
    await tester.pump();
  }

  DioException timeout(RequestOptions r) => DioException(requestOptions: r, type: DioExceptionType.receiveTimeout);

  /// O servidor grava a correção, mas a resposta se perde (uma vez).
  void loseFirstPutResponse() {
    var lost = false;
    backend.override = (r) async {
      if (r.method == 'PUT' && !lost) {
        lost = true;
        await backend.handle(r);
        throw timeout(r);
      }
      return null;
    };
  }

  group('A1. lote confirmado = lote revisado', () {
    testWidgets('remoção com resposta perdida: bloqueia, consulta o mesmo lote e não reenvia', (tester) async {
      final server = await pumpHome(tester);
      await pasteAndVerify(tester, 'Rua A, 1\nRua C, 3');
      expect(confirmEnabled(tester), isTrue);
      loseFirstPutResponse();
      await editLine(tester, 'Rua C, 3');
      await tester.pump();
      expect(confirmEnabled(tester), isFalse, reason: 'a prévia antiga não pode ser confirmada');
      await settle(tester);

      expect(puts(server), hasLength(1), reason: 'nada de PUT às cegas');
      expect(calls(server, 'POST', '/api/v1/imports'), hasLength(1), reason: 'nenhum lote novo');
      expect(server.requests.where((r) => r.method == 'GET' && r.path == '/api/v1/imports/batch-1'), isNotEmpty);
      expect(entry(tester).text, 'Rua A, 1', reason: 'a linha removida não volta');
      expect(find.text('Rua C, 3'), findsNothing);
      expect(find.text('A lista mudou no servidor. Confira as linhas antes de adicionar.'), findsOneWidget);
      expect(confirmEnabled(tester), isFalse, reason: 'exige nova conferência');

      await tapText(tester, 'Conferi as linhas');
      expect(confirmEnabled(tester), isTrue);
      await tapText(tester, 'Criar rota e adicionar');
      expect(find.text('1 encomenda adicionada à Rota 17/12/2026'), findsOneWidget);
    });

    testWidgets('correção de endereço com resposta perdida: o texto corrigido fica, sem reenvio', (tester) async {
      final server = await pumpHome(tester);
      await pasteAndVerify(tester, 'Rua A, 1\nRua C, 3');
      loseFirstPutResponse();
      await editLine(tester, 'Rua C, 3', to: 'Rua C, 30');
      await tester.pump();
      expect(confirmEnabled(tester), isFalse);
      expect(calls(server, 'POST', '/api/v1/routes'), isEmpty);
      await settle(tester);

      expect(puts(server), hasLength(1));
      expect(entry(tester).text, 'Rua A, 1\nRua C, 30');
      expect(find.text('Rua C, 30'), findsOneWidget, reason: 'mostra o que o servidor processou');
      expect(confirmEnabled(tester), isFalse);
      await tapText(tester, 'Conferi as linhas');
      expect(confirmEnabled(tester), isTrue);
    });

    testWidgets('conflito de versão: a correção pretendida fica pendente e só é reenviada a pedido', (tester) async {
      final server = await pumpHome(tester);
      await pasteAndVerify(tester, 'Rua A, 1\nRua C, 3');
      (backend.batches['batch-1']!)['version'] = 5; // outro aparelho mexeu no lote
      await editLine(tester, 'Rua C, 3', to: 'Rua C, 30');
      await settle(tester);

      expect(puts(server), hasLength(1));
      expect(confirmEnabled(tester), isFalse);
      expect(find.text('A correção da linha 2 não foi salva.'), findsOneWidget);
      expect(entry(tester).text, 'Rua A, 1\nRua C, 3', reason: 'o rascunho segue o servidor até salvar');

      await tapText(tester, 'Salvar correção de novo');
      await settle(tester);
      expect(puts(server), hasLength(2));
      expect(entry(tester).text, 'Rua A, 1\nRua C, 30');
      await tapText(tester, 'Conferi as linhas');
      expect(confirmEnabled(tester), isTrue);
    });

    testWidgets('consulta falha: oferece nova tentativa sem lote novo', (tester) async {
      final server = await pumpHome(tester);
      await pasteAndVerify(tester, 'Rua A, 1\nRua C, 3');
      var failGets = true;
      var lost = false;
      backend.override = (r) async {
        if (r.method == 'PUT' && !lost) {
          lost = true;
          await backend.handle(r);
          throw timeout(r);
        }
        if (failGets && r.method == 'GET' && r.path == '/api/v1/imports/batch-1') {
          return problem(503, 'UNAVAILABLE');
        }
        return null;
      };
      await editLine(tester, 'Rua C, 3');
      await settle(tester);
      expect(find.text('Não deu para conferir a lista no servidor.'), findsOneWidget);
      expect(confirmEnabled(tester), isFalse);

      failGets = false;
      await tapText(tester, 'Conferir de novo');
      await settle(tester);
      expect(entry(tester).text, 'Rua A, 1');
      expect(calls(server, 'POST', '/api/v1/imports'), hasLength(1));
      expect(puts(server), hasLength(1));
    });

    testWidgets('descarte ou troca de conta durante a conferência: a resposta atrasada não volta', (tester) async {
      await pumpHome(tester);
      await pasteAndVerify(tester, 'Rua A, 1\nRua C, 3');
      var lost = false;
      backend.override = (r) async {
        if (r.method == 'PUT' && !lost) {
          lost = true;
          await backend.handle(r);
          throw timeout(r);
        }
        if (r.method == 'GET' && r.path == '/api/v1/imports/batch-1') {
          await Future<void>.delayed(const Duration(seconds: 2));
        }
        return null;
      };
      await editLine(tester, 'Rua C, 3');
      await tester.pump(const Duration(milliseconds: 100));
      await store.start(const SessionTokens(accessToken: 'b', refreshToken: 'rb'));
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(entry(tester).hasDraft, isFalse);
      expect(entry(tester).batch, isNull);
    });
  });

  group('A2. lote vazio, contagens e destino invalidado', () {
    testWidgets('remover a única linha: estado vazio, sem rota nem commit', (tester) async {
      final server = await pumpHome(tester);
      await pasteAndVerify(tester, 'Rua A, 1');
      await editLine(tester, 'Rua A, 1');
      await settle(tester);
      expect(find.text('Nenhuma encomenda na lista. Todas as linhas foram tiradas.'), findsOneWidget);
      expect(find.text('Adicionar endereços'), findsOneWidget);
      expect(confirmEnabled(tester), isFalse);
      expect(calls(server, 'POST', '/api/v1/routes'), isEmpty);
      expect(commits(server), isEmpty);
    });

    testWidgets('servidor antigo dando lote vazio como pronto: o app não confirma zero encomendas', (tester) async {
      backend.emptyBlocker = false;
      final server = await pumpHome(tester);
      await pasteAndVerify(tester, 'Rua A, 1\nRua C, 3');
      await editLine(tester, 'Rua A, 1');
      await settle(tester);
      await editLine(tester, 'Rua C, 3');
      await settle(tester);
      expect(confirmEnabled(tester), isFalse);
      expect(find.text('Nenhuma encomenda na lista. Todas as linhas foram tiradas.'), findsOneWidget);
      expect(find.textContaining('0 encomenda'), findsNothing);
      expect(commits(server), isEmpty);
    });

    testWidgets('linha sem grupo conta como parada; três encomendas no mesmo endereço seguem uma parada', (
      tester,
    ) async {
      backend.ungroupedLines = {4};
      await pumpHome(tester);
      await pasteAndVerify(
        tester,
        'Rua A, 1 | Pedido: SINT-1\nRua A, 1 | Pedido: SINT-2\nRua A, 1 | Pedido: SINT-3\nRua Sem Grupo',
      );
      expect(find.text('4 linhas · 2 paradas · 4 encomendas'), findsOneWidget);
    });

    testWidgets('rota arquivada após a listagem (404): não escolhe sozinho a única rota restante', (tester) async {
      backend.routes.addAll([
        for (final (id, name) in [('r1', 'Manhã'), ('r2', 'Tarde')])
          {
            'id': id,
            'serviceDate': '2026-12-17',
            'name': name,
            'createdAt': '2026-12-17T08:00:00Z',
            'stops': 0,
            'parcels': 0,
          },
      ]);
      final server = await pumpHome(tester);
      await pasteAndVerify(tester, 'Rua A, 1');
      await tapText(tester, 'Tarde');
      backend.override = (r) async {
        if (r.path.endsWith('/commit')) {
          backend.routes.removeWhere((x) => x['id'] == 'r2'); // arquivada em outro aparelho
          return problem(404, 'NOT_FOUND');
        }
        return null;
      };
      await tapText(tester, 'Adicionar à rota');
      expect(find.text('A rota escolhida não existe mais. Escolha outra.'), findsOneWidget);
      expect(confirmEnabled(tester), isFalse, reason: '"Manhã" não é escolhida em silêncio');
      backend.override = null;
      await tapText(tester, 'Manhã');
      await tapText(tester, 'Adicionar à rota');
      expect(commits(server).last.path, '/api/v1/routes/r1/imports/batch-1/commit');
    });

    testWidgets('única rota arquivada (404) e lista vazia: exige escolher "Nova rota"', (tester) async {
      backend.routes.add({
        'id': 'r1',
        'serviceDate': '2026-12-17',
        'name': 'Manhã',
        'createdAt': '2026-12-17T08:00:00Z',
        'stops': 0,
        'parcels': 0,
      });
      final server = await pumpHome(tester);
      await pasteAndVerify(tester, 'Rua A, 1');
      backend.override = (r) async {
        if (r.path.endsWith('/commit')) {
          backend.routes.clear();
          return problem(404, 'NOT_FOUND');
        }
        return null;
      };
      await tapText(tester, 'Adicionar à rota');
      expect(confirmEnabled(tester), isFalse, reason: 'não cria rota nova sem a escolha');
      expect(calls(server, 'POST', '/api/v1/routes'), isEmpty);
      backend.override = null;
      await tapText(tester, 'Nova rota de hoje');
      expect(confirmEnabled(tester), isTrue);
    });
  });
}
