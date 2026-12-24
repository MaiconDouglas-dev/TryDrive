import 'dart:convert';

import 'package:delivery_intelligence/app/router.dart';
import 'package:delivery_intelligence/app/routes.dart';
import 'package:delivery_intelligence/core/session/token_store.dart';
import 'package:delivery_intelligence/features/address_entry/application/address_entry_controller.dart';
import 'package:delivery_intelligence/features/routes/application/home_providers.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/app_harness.dart';
import '../../support/fake_adapter.dart';
import '../../support/fake_delivery_backend.dart';

/// Três encomendas distintas no mesmo endereço (dados sintéticos).
const sameBuilding =
    'Pedido: SINT-0001 | Logradouro: Avenida Paulista | Número: 1578 | Complemento: Apto 11 | Cidade: São Paulo | UF: SP\n'
    'Pedido: SINT-0002 | Logradouro: Avenida Paulista | Número: 1578 | Complemento: Apto 52 | Cidade: São Paulo | UF: SP\n'
    'Pedido: SINT-0003 | Logradouro: Avenida Paulista | Número: 1578 | Complemento: Apto 103 | Cidade: São Paulo | UF: SP';

void main() {
  late FakeDeliveryBackend backend;
  late InMemoryTokenStore store;

  setUp(() {
    backend = FakeDeliveryBackend();
  });

  // A sessão nasce dentro do teste (zona de tempo simulado), não no setUp.
  Future<FakeAdapter> pumpHome(WidgetTester tester, {Size size = const Size(390, 844), double textScale = 1}) =>
      pumpApp(
        tester,
        store: store = InMemoryTokenStore(testTokens),
        size: size,
        textScale: textScale,
        overrides: [clockProvider.overrideWithValue(() => DateTime(2026, 12, 17, 10))],
        server: backend.handle,
      );

  ProviderContainer container(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
  String location(WidgetTester tester) => container(tester).read(routerProvider).state.matchedLocation;

  /// Rola a lista até o widget existir e aparecer (ListView só constrói o que está perto da tela).
  Future<void> reveal(WidgetTester tester, Finder finder) async {
    // A lista da tela (não o rolamento interno de um campo de texto de várias linhas).
    // Move a posição direto (arrastar poderia cair dentro do campo de texto).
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

  Future<void> pasteAndReview(WidgetTester tester, String text) async {
    await reveal(tester, find.text('Colar lista'));
    await tester.tap(find.text('Colar lista'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), text);
    await tester.pumpAndSettle();
    await reveal(tester, find.text('Conferir endereços'));
    await tester.tap(find.text('Conferir endereços'));
    await tester.pumpAndSettle();
  }

  /// Toca em "Verificar endereços" e deixa a consulta ao lote andar (sem pumpAndSettle: há indicador girando).
  Future<void> verify(WidgetTester tester, {int seconds = 2}) async {
    await reveal(tester, find.text('Verificar endereços'));
    await tester.tap(find.text('Verificar endereços'));
    for (var i = 0; i < seconds * 4; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    await tester.pump();
  }

  Iterable<RequestOptions> calls(FakeAdapter server, String method, String path) =>
      server.requests.where((r) => r.method == method && r.path == path);

  testWidgets('colagem: linhas vazias ignoradas, prévia local antes de enviar e nada sai sem o toque', (tester) async {
    final server = await pumpHome(tester);
    await pasteAndReview(tester, 'Rua A, 1\n\n  \nRua B, 2\nRua A, 1');
    expect(location(tester), AppRoutes.entryReview);
    expect(find.text('3 ENDEREÇOS'), findsOneWidget);
    expect(find.text('Igual ao endereço 1. Confira se é outra encomenda.'), findsOneWidget);
    expect(find.textContaining('enviados ao servidor'), findsOneWidget);
    expect(calls(server, 'POST', '/api/v1/imports'), isEmpty);
  });

  testWidgets('linha longa e limite de linhas impedem enviar até corrigir', (tester) async {
    await pumpHome(tester);
    await pasteAndReview(tester, 'Rua A, 1\n${'x' * 301}');
    expect(find.text('Mais de 300 caracteres. Encurte antes de enviar.'), findsOneWidget);
    await reveal(tester, find.text('Verificar endereços'));
    final button = tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Verificar endereços'));
    expect(button.onPressed, isNull);

    await tester.ensureVisible(find.text('x' * 301));
    await tester.pumpAndSettle();
    await tester.tap(find.text('x' * 301));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Rua C, 3');
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    expect(find.text('Rua C, 3'), findsOneWidget);
    await reveal(tester, find.text('Verificar endereços'));
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Verificar endereços')).onPressed, isNotNull);

    await reveal(tester, find.text('Editar como texto'));
    await tester.tap(find.text('Editar como texto'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), List.filled(501, 'Rua A, 1').join('\n'));
    await tester.pumpAndSettle();
    expect(find.text('São 501 endereços. O limite é 500 por vez.'), findsOneWidget);
  });

  testWidgets('remover uma entrada antes de enviar', (tester) async {
    await pumpHome(tester);
    await pasteAndReview(tester, 'Rua A, 1\nRua B, 2');
    await tester.tap(find.text('Rua B, 2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remover'));
    await tester.pumpAndSettle();
    expect(find.text('Rua B, 2'), findsNothing);
    expect(find.text('1 ENDEREÇO'), findsOneWidget);
  });

  testWidgets('três encomendas no mesmo endereço: uma parada, três encomendas, rota criada só na confirmação', (
    tester,
  ) async {
    backend.pollsUntilLocated = 2;
    final server = await pumpHome(tester);
    await pasteAndReview(tester, sameBuilding);
    await verify(tester, seconds: 4);
    final sent = jsonDecode(calls(server, 'POST', '/api/v1/imports').single.data as String) as Map;
    expect(sent, {'source': 'PASTE', 'text': sameBuilding});
    expect(find.text('3 encomendas ativas · 1 parada prevista · nenhuma pendência'), findsOneWidget);
    expect(find.text('Tudo pronto'), findsOneWidget);
    expect(calls(server, 'POST', '/api/v1/routes'), isEmpty, reason: 'verificar não cria rota');

    await reveal(tester, find.text('Criar rota e adicionar'));
    await tester.tap(find.text('Criar rota e adicionar'));
    await tester.pumpAndSettle();
    expect(calls(server, 'POST', '/api/v1/routes'), hasLength(1));
    final commit = server.requests.singleWhere((r) => r.path.endsWith('/commit'));
    expect(commit.queryParameters['onDuplicateParcel'], 'REJECT');
    expect(find.text('3 encomendas adicionadas à Rota 17/12/2026'), findsOneWidget);
    expect(
      server.requests.where((r) => r.path.startsWith('/api/v1/routes/') && r.path.contains('optimizations')),
      isEmpty,
    );

    await tester.tap(find.text('Voltar ao início'));
    await tester.pumpAndSettle();
    expect(location(tester), AppRoutes.home);
    expect(find.text('Planejando · 1 parada · 3 encomendas · 0 entregues'), findsOneWidget);
    expect(container(tester).read(addressEntryProvider).hasDraft, isFalse, reason: 'endereços apagados ao concluir');
  });

  testWidgets('consulta progressiva: 1, 2, 3, 4 e 5 s, e para quando termina', (tester) async {
    backend.pollsUntilLocated = 6;
    final server = await pumpHome(tester);
    await pasteAndReview(tester, 'Rua A, 1');
    await tester.tap(find.text('Verificar endereços'));
    await tester.pump();
    int gets() => server.requests.where((r) => r.method == 'GET' && r.path.startsWith('/api/v1/imports/')).length;
    // Consultas esperadas em 1, 3, 6, 10, 15 e 20 s depois do envio (intervalos 1, 2, 3, 4, 5, 5).
    var elapsed = Duration.zero;
    Future<void> advanceTo(Duration t) async {
      await tester.pump(t - elapsed);
      elapsed = t;
    }

    for (final (i, second) in [1, 3, 6, 10, 15, 20].indexed) {
      await advanceTo(Duration(seconds: second) - const Duration(milliseconds: 10));
      expect(gets(), i, reason: 'antes de ${second}s');
      await advanceTo(Duration(seconds: second) + const Duration(milliseconds: 10));
      expect(gets(), i + 1, reason: 'depois de ${second}s');
    }
    await tester.pump(const Duration(seconds: 30));
    expect(gets(), 6, reason: 'lote localizado: sem mais consultas');
    expect(find.text('Tudo pronto'), findsOneWidget);
  });

  testWidgets('segundo plano pausa a consulta e a volta retoma pelo mesmo lote', (tester) async {
    backend.pollsUntilLocated = 2;
    final server = await pumpHome(tester);
    await pasteAndReview(tester, 'Rua A, 1');
    await tester.tap(find.text('Verificar endereços'));
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump(const Duration(seconds: 20));
    final batchGets = server.requests.where((r) => r.method == 'GET' && r.path.startsWith('/api/v1/imports/'));
    expect(batchGets, isEmpty);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(batchGets.map((r) => r.path).toSet(), {'/api/v1/imports/batch-1'});
    expect(calls(server, 'POST', '/api/v1/imports'), hasLength(1));
    await tester.pumpAndSettle();
    expect(find.text('Tudo pronto'), findsOneWidget);
  });

  testWidgets('falha de localização oferece a tentativa prevista pelo servidor', (tester) async {
    backend.finalGeo = (_) => 'FAILED';
    final server = await pumpHome(tester);
    await pasteAndReview(tester, 'Rua A, 1');
    await verify(tester);
    expect(find.text('Há pendências para resolver'), findsOneWidget);
    expect(find.textContaining('Não foi possível localizar agora'), findsOneWidget);
    await reveal(tester, find.text('Tentar localizar de novo'));
    await tester.tap(find.text('Tentar localizar de novo'));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(calls(server, 'POST', '/api/v1/imports/batch-1/geocoding/retry'), hasLength(1));
    await tester.pumpAndSettle();
    expect(find.text('Tudo pronto'), findsOneWidget);
  });

  testWidgets('lote bloqueado: pendência por linha e volta ao texto para corrigir', (tester) async {
    backend.reviewIssues = {1: 'MISSING_NUMBER'};
    final server = await pumpHome(tester);
    await pasteAndReview(tester, 'Rua A\nRua B, 2');
    await verify(tester);
    expect(find.text('Há pendências para resolver'), findsOneWidget);
    expect(find.text('• Há linhas com problemas a corrigir.'), findsOneWidget);
    expect(find.textContaining('Falta o número.'), findsOneWidget);
    expect(find.text('Criar rota e adicionar'), findsNothing);

    await reveal(tester, find.text('Corrigir no texto'));
    await tester.tap(find.text('Corrigir no texto'));
    await tester.pumpAndSettle();
    expect(location(tester), AppRoutes.entryPaste);
    expect(find.text('Rua A\nRua B, 2'), findsOneWidget, reason: 'o texto continua lá');
    backend.reviewIssues = {};
    await tester.enterText(find.byType(TextField), 'Rua A, 1\nRua B, 2');
    await tester.tap(find.text('Conferir endereços'));
    await tester.pumpAndSettle();
    await verify(tester);
    expect(find.text('Tudo pronto'), findsOneWidget);
    expect(calls(server, 'POST', '/api/v1/imports'), hasLength(2), reason: 'texto corrigido = lote novo');
  });

  testWidgets('várias rotas: exige escolher o destino e usa a rota escolhida', (tester) async {
    for (final (id, name) in [('r1', 'Manhã'), ('r2', 'Tarde')]) {
      backend.routes.add({
        'id': id,
        'serviceDate': '2026-12-17',
        'name': name,
        'createdAt': '2026-12-17T08:00:00Z',
        'stops': 0,
        'parcels': 0,
      });
    }
    final server = await pumpHome(tester);
    await tester.tap(find.text('Adicionar parada'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, 'Colar lista'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Rua A, 1');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Conferir endereços'));
    await tester.pumpAndSettle();
    await verify(tester);
    expect(find.text('Escolha em qual rota adicionar.'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Adicionar à rota')).onPressed, isNull);
    await reveal(tester, find.text('Tarde').last);
    await tester.tap(find.text('Tarde').last);
    await tester.pumpAndSettle();
    await reveal(tester, find.text('Adicionar à rota'));
    await tester.tap(find.text('Adicionar à rota'));
    await tester.pumpAndSettle();
    expect(
      server.requests.singleWhere((r) => r.path.endsWith('/commit')).path,
      '/api/v1/routes/r2/imports/batch-1/commit',
    );
    expect(calls(server, 'POST', '/api/v1/routes'), isEmpty);
  });

  testWidgets('encomenda já na rota: 409 com as linhas, nada some em silêncio', (tester) async {
    backend.override = (r) async => r.path.endsWith('/commit')
        ? problem(
            409,
            'PARCEL_ALREADY_IN_ROUTE',
            extra: {
              'lineNos': [2],
            },
          )
        : null;
    await pumpHome(tester);
    await pasteAndReview(tester, 'Rua A, 1\nRua B, 2');
    await verify(tester);
    await reveal(tester, find.text('Criar rota e adicionar'));
    await tester.tap(find.text('Criar rota e adicionar'));
    await tester.pumpAndSettle();
    expect(find.text('Esta encomenda já está na rota (linha 2). Corrija a lista.'), findsOneWidget);
    expect(find.text('Tudo pronto'), findsOneWidget, reason: 'o lote continua para corrigir ou tentar de novo');
  });

  testWidgets('rota criada e associação falhou: a nova tentativa usa a mesma rota', (tester) async {
    var failCommit = true;
    backend.override = (r) async => failCommit && r.path.endsWith('/commit') ? problem(503, 'UNAVAILABLE') : null;
    final server = await pumpHome(tester);
    await pasteAndReview(tester, 'Rua A, 1');
    await verify(tester);
    await reveal(tester, find.text('Criar rota e adicionar'));
    await tester.tap(find.text('Criar rota e adicionar'));
    await tester.pumpAndSettle();
    expect(find.textContaining('A lista não entrou na rota'), findsOneWidget);
    failCommit = false;
    await reveal(tester, find.text('Conferi as linhas'));
    await tester.tap(find.text('Conferi as linhas'));
    await tester.pumpAndSettle();
    await reveal(tester, find.text('Adicionar à rota'));
    await tester.tap(find.text('Adicionar à rota'));
    await tester.pumpAndSettle();
    expect(calls(server, 'POST', '/api/v1/routes'), hasLength(1), reason: 'a rota criada foi preservada');
    expect(find.text('1 encomenda adicionada à Rota 17/12/2026'), findsOneWidget);
  });

  testWidgets('timeout ao associar: confere o lote no servidor antes de repetir', (tester) async {
    var commits = 0;
    backend.override = (r) async {
      if (r.path.endsWith('/commit') && commits++ == 0) {
        await backend.handle(r); // o servidor gravou, mas a resposta se perdeu
        throw DioException(requestOptions: r, type: DioExceptionType.receiveTimeout);
      }
      return null;
    };
    final server = await pumpHome(tester);
    await pasteAndReview(tester, 'Rua A, 1');
    await verify(tester);
    await reveal(tester, find.text('Criar rota e adicionar'));
    await tester.tap(find.text('Criar rota e adicionar'));
    await tester.pumpAndSettle();
    expect(find.text('1 encomenda adicionada à Rota 17/12/2026'), findsOneWidget);
    expect(server.requests.where((r) => r.path.endsWith('/commit')), hasLength(1), reason: 'sem repetir às cegas');
  });

  testWidgets('timeout ao criar a rota: nada é associado por suposição; tocar de novo usa a mesma rota', (
    tester,
  ) async {
    var creates = 0;
    backend.override = (r) async {
      if (r.method == 'POST' && r.path == '/api/v1/routes' && creates++ == 0) {
        await backend.handle(r);
        throw DioException(requestOptions: r, type: DioExceptionType.receiveTimeout);
      }
      return null;
    };
    final server = await pumpHome(tester);
    await pasteAndReview(tester, 'Rua A, 1');
    await verify(tester);
    await reveal(tester, find.text('Criar rota e adicionar'));
    await tester.tap(find.text('Criar rota e adicionar'));
    await tester.pumpAndSettle();
    expect(server.requests.where((r) => r.path.endsWith('/commit')), isEmpty);
    expect(
      find.text('Não deu para confirmar se a rota foi criada. Toque de novo: a mesma rota será usada, sem duplicar.'),
      findsOneWidget,
    );
    await reveal(tester, find.text('Criar rota e adicionar'));
    await tester.tap(find.text('Criar rota e adicionar'));
    await tester.pumpAndSettle();
    expect(calls(server, 'POST', '/api/v1/routes'), hasLength(2));
    expect(backend.routes, hasLength(1), reason: 'a mesma chave devolveu a mesma rota');
    expect(find.text('1 encomenda adicionada à Rota 17/12/2026'), findsOneWidget);
  });

  testWidgets('toques repetidos em confirmar enviam uma vez só', (tester) async {
    final server = await pumpHome(tester);
    await pasteAndReview(tester, 'Rua A, 1');
    await verify(tester);
    await reveal(tester, find.text('Criar rota e adicionar'));
    await tester.tap(find.text('Criar rota e adicionar'));
    await tester.tap(find.text('Criar rota e adicionar'), warnIfMissed: false);
    await tester.tap(find.text('Criar rota e adicionar'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(calls(server, 'POST', '/api/v1/routes'), hasLength(1));
    expect(server.requests.where((r) => r.path.endsWith('/commit')), hasLength(1));
  });

  testWidgets('limite do plano é explicado sem alegar sucesso', (tester) async {
    backend.override = (r) async =>
        r.path.endsWith('/commit') ? problem(403, 'ENTITLEMENT_EXCEEDED', extra: {'limit': 20}) : null;
    await pumpHome(tester);
    await pasteAndReview(tester, 'Rua A, 1');
    await verify(tester);
    await reveal(tester, find.text('Criar rota e adicionar'));
    await tester.tap(find.text('Criar rota e adicionar'));
    await tester.pumpAndSettle();
    expect(find.text('Seu plano permite até 20 paradas por rota.'), findsOneWidget);
    expect(find.textContaining('adicionada'), findsNothing);
  });

  testWidgets('rascunho sobrevive à navegação e o descarte pede confirmação', (tester) async {
    await pumpHome(tester);
    await pasteAndReview(tester, 'Rua A, 1\nRua B, 2');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(location(tester), AppRoutes.home);
    expect(find.text('Endereços em conferência'), findsOneWidget);
    expect(find.text('2 endereços aguardando'), findsOneWidget);
    await tester.tap(find.text('Endereços em conferência'));
    await tester.pumpAndSettle();
    expect(find.text('Rua B, 2'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Descartar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(find.text('Endereços em conferência'), findsOneWidget);
    await tester.tap(find.text('Descartar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Descartar').last);
    await tester.pumpAndSettle();
    expect(find.text('Endereços em conferência'), findsNothing);
  });

  testWidgets('descartar durante a verificação cancela a consulta e ignora a resposta antiga', (tester) async {
    backend.pollsUntilLocated = 100;
    final server = await pumpHome(tester);
    await pasteAndReview(tester, 'Rua A, 1');
    await verify(tester);
    container(tester).read(addressEntryProvider.notifier).discard();
    final before = server.requests.length;
    await tester.pump(const Duration(seconds: 30));
    expect(server.requests.length, before);
    expect(container(tester).read(addressEntryProvider).hasDraft, isFalse);
  });

  testWidgets('troca de conta apaga o rascunho da conta anterior', (tester) async {
    await pumpHome(tester);
    await pasteAndReview(tester, 'Rua A, 1');
    expect(container(tester).read(addressEntryProvider).hasDraft, isTrue);
    await store.start(const SessionTokens(accessToken: 'b', refreshToken: 'rb'));
    await tester.pumpAndSettle();
    expect(container(tester).read(addressEntryProvider).hasDraft, isFalse);
  });

  testWidgets('endereço digitado: valida no aparelho e entra na conferência com os campos preservados', (tester) async {
    final server = await pumpHome(tester);
    await tester.tap(find.text('Digitar endereço'));
    await tester.pumpAndSettle();
    await reveal(tester, find.text('Adicionar à conferência'));
    await tester.tap(find.text('Adicionar à conferência'));
    await tester.pumpAndSettle();
    expect(find.text('Informe o logradouro.'), findsOneWidget);
    expect(find.text('Informe cidade e UF, ou o CEP.'), findsOneWidget);

    Future<void> fill(String label, String value) async {
      final field = find.byWidgetPredicate((w) => w is TextField && w.decoration?.labelText == label);
      await reveal(tester, field);
      await tester.enterText(field, value);
      await tester.pump();
    }

    await fill('Logradouro', 'Avenida Paulista');
    await fill('Número', '1578');
    await fill('Complemento', 'Apto 11');
    await fill('Cidade', 'São Paulo');
    await fill('UF', 'SP');
    await fill('CEP', '01310-200');
    await fill('Código da encomenda', 'SINT-0001');
    await reveal(tester, find.text('Adicionar à conferência'));
    await tester.tap(find.text('Adicionar à conferência'));
    await tester.pumpAndSettle();
    expect(location(tester), AppRoutes.entryReview);
    await verify(tester);
    final sent = jsonDecode(calls(server, 'POST', '/api/v1/imports').single.data as String) as Map;
    expect(
      sent['text'],
      'Pedido: SINT-0001 | Logradouro: Avenida Paulista | Número: 1578 | Complemento: Apto 11 | Cidade: São Paulo'
      ' | UF: SP | CEP: 01310200',
    );
    expect(find.text('Avenida Paulista, 1578'), findsOneWidget);
  });

  testWidgets('"próximo" no número vai ao complemento, sem parar no interruptor S/N', (tester) async {
    await pumpHome(tester);
    await tester.tap(find.text('Digitar endereço'));
    await tester.pumpAndSettle();
    final number = find.byWidgetPredicate((w) => w is TextField && w.decoration?.labelText == 'Número');
    await tester.tap(number);
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    final complement = tester.widget<TextField>(
      find.byWidgetPredicate((w) => w is TextField && w.decoration?.labelText == 'Complemento'),
    );
    expect(complement.focusNode!.hasFocus, isTrue);
  });

  testWidgets('área de transferência só é lida no toque', (tester) async {
    var reads = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') {
        reads++;
        return {'text': 'Rua A, 1\nRua B, 2'};
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await pumpHome(tester);
    await tester.tap(find.text('Colar lista'));
    await tester.pumpAndSettle();
    expect(reads, 0);
    await tester.tap(find.text('Colar da área de transferência'));
    await tester.pumpAndSettle();
    expect(reads, 1);
    expect(find.text('2 endereços'), findsOneWidget);
  });

  for (final width in [320.0, 375.0, 430.0]) {
    testWidgets('formulário, colagem e conferência sem overflow em $width pt com texto 2x', (tester) async {
      await pumpHome(tester, size: Size(width, 700), textScale: 2);
      await reveal(tester, find.text('Digitar endereço'));
      await tester.tap(find.text('Digitar endereço'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await pasteAndReview(tester, sameBuilding);
      expect(tester.takeException(), isNull);
      await verify(tester);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
