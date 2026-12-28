import 'dart:async';
import 'dart:convert';

import 'package:delivery_intelligence/app/router.dart';
import 'package:delivery_intelligence/app/routes.dart';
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

/// Regressões da CTO REVIEW 011-R1: destino da confirmação, idempotência da criação de rota, limpeza no sucesso,
/// nova tentativa de localização e reaproveitamento do lote. Dados sempre sintéticos.
void main() {
  late FakeDeliveryBackend backend;
  late InMemoryTokenStore store;
  late DateTime now;

  setUp(() {
    backend = FakeDeliveryBackend();
    now = DateTime(2026, 12, 17, 10);
  });

  Future<FakeAdapter> pumpHome(WidgetTester tester) => pumpApp(
    tester,
    store: store = InMemoryTokenStore(testTokens),
    overrides: [clockProvider.overrideWithValue(() => now)],
    server: backend.handle,
  );

  ProviderContainer container(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
  AddressEntryState entry(WidgetTester tester) => container(tester).read(addressEntryProvider);
  String location(WidgetTester tester) => container(tester).read(routerProvider).state.matchedLocation;
  Iterable<RequestOptions> calls(FakeAdapter server, String method, String path) =>
      server.requests.where((r) => r.method == method && r.path == path);
  Iterable<RequestOptions> commits(FakeAdapter server) => server.requests.where((r) => r.path.endsWith('/commit'));
  bool isRecovery(RequestOptions r) => r.path.endsWith('/commit-recovery');
  Iterable<RequestOptions> recoveries(FakeAdapter server) => server.requests.where(isRecovery);

  /// O servidor desfez a gravação (rollback) do único lote.
  void undoCommit() {
    backend.batches.values.single
      ..['committedRouteId'] = null
      ..['version'] = 0;
    backend.commitIntents.clear();
  }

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

  /// Com rota no dia, "Colar lista" fica no menu "Adicionar parada"; sem rota, é um botão da Home.
  Future<void> openPaste(WidgetTester tester) async {
    if (find.text('Adicionar parada').evaluate().isNotEmpty) {
      await tester.tap(find.text('Adicionar parada'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(MenuItemButton, 'Colar lista'));
      await tester.pumpAndSettle();
    } else {
      await tapText(tester, 'Colar lista');
    }
  }

  Future<void> pasteAndReview(WidgetTester tester, String text) async {
    await openPaste(tester);
    await tester.enterText(find.byType(TextField), text);
    await tester.pumpAndSettle();
    await tapText(tester, 'Conferir endereços');
  }

  Future<void> verify(WidgetTester tester) async {
    await reveal(tester, find.text('Verificar endereços'));
    await tester.tap(find.text('Verificar endereços'));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    await tester.pumpAndSettle();
  }

  VoidCallback? onPressed(WidgetTester tester, String label) => tester
      .widget<ButtonStyleButton>(
        find.ancestor(of: find.text(label).last, matching: find.byWidgetPredicate((w) => w is ButtonStyleButton)).first,
      )
      .onPressed;

  void addRoute(String id, String name, {String day = '2026-12-17', String createdAt = '2026-12-17T08:00:00Z'}) =>
      backend.routes.add({
        'id': id,
        'serviceDate': day,
        'name': name,
        'createdAt': createdAt,
        'stops': 0,
        'parcels': 0,
      });

  /// Segundo plano e volta, passando por todos os estados (o AppLifecycleListener exige a sequência).
  void backgroundAndBack(WidgetTester tester) {
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
  }

  DioException timeout(RequestOptions r) => DioException(requestOptions: r, type: DioExceptionType.receiveTimeout);

  group('1. resposta perdida na criação da rota', () {
    testWidgets('a rota B de outro aparelho nunca recebe o lote de A por inferência', (tester) async {
      var creates = 0;
      backend.override = (r) async {
        if (r.method == 'POST' && r.path == '/api/v1/routes' && creates++ == 0) {
          await backend.handle(r); // A gravada; a resposta se perde
          addRoute('route-b', 'Rota do outro aparelho', createdAt: '2026-12-17T09:59:00Z');
          throw timeout(r);
        }
        return null;
      };
      final server = await pumpHome(tester);
      await pasteAndReview(tester, 'Rua A, 1');
      await verify(tester);
      await tapText(tester, 'Criar rota e adicionar');

      expect(
        commits(server).where((r) => r.path.contains('route-b')),
        isEmpty,
        reason: 'nada vai para B por diferença',
      );
      expect(backend.batches['batch-1']!['committedRouteId'], isNot('route-b'));
      expect(entry(tester).phase, isNot(EntryPhase.done), reason: 'sem comprovar a rota, não há sucesso');

      // A mesma intenção, repetida: o servidor devolve A pela chave e o lote vai para A.
      await tapText(tester, 'Criar rota e adicionar');
      final created = calls(server, 'POST', '/api/v1/routes').toList();
      expect(created, hasLength(2));
      expect(created.map((r) => r.headers['Idempotency-Key']).toSet(), hasLength(1), reason: 'mesma chave');
      expect(backend.routes.where((r) => r['id'] != 'route-b'), hasLength(1), reason: 'uma rota A só');
      expect(backend.batches['batch-1']!['committedRouteId'], backend.routeKeys.values.single);
      expect(find.text('1 encomenda adicionada à Rota 17/12/2026'), findsOneWidget);
    });

    testWidgets('gravação tardia e falha da consulta: a nova tentativa não cria segunda rota', (tester) async {
      RequestOptions? delayed;
      var creates = 0;
      var inner = false; // chamadas do próprio override ao servidor seguem o fluxo normal
      backend.override = (r) async {
        if (inner || r.method != 'POST' || r.path != '/api/v1/routes') {
          return null;
        }
        if (creates++ == 0) {
          delayed = r; // o servidor ainda vai gravar esta criação
          backend.failRouteLists = true; // e a consulta de conferência falha
          throw timeout(r);
        }
        inner = true;
        try {
          final response = await backend.handle(r);
          await backend.handle(delayed!); // a gravação atrasada chega depois da nova tentativa
          return response;
        } finally {
          inner = false;
        }
      };
      final server = await pumpHome(tester);
      await pasteAndReview(tester, 'Rua A, 1');
      await verify(tester);
      await tapText(tester, 'Criar rota e adicionar');
      expect(entry(tester).phase, isNot(EntryPhase.done), reason: 'sem resposta não há sucesso por suposição');

      backend.failRouteLists = false;
      container(tester).invalidate(todayRoutesProvider);
      await tester.pumpAndSettle();
      await tapText(tester, 'Criar rota e adicionar');
      expect(backend.routes, hasLength(1), reason: 'a gravação atrasada e a nova tentativa são a mesma rota');
      expect(commits(server), hasLength(1));
      expect(find.text('1 encomenda adicionada à Rota 17/12/2026'), findsOneWidget);
    });
  });

  group('2. destino confirmado = destino na tela', () {
    testWidgets('lista do dia com erro bloqueia a confirmação e oferece nova tentativa', (tester) async {
      addRoute('r1', 'Manhã');
      final server = await pumpHome(tester);
      await pasteAndReview(tester, 'Rua A, 1');
      backend.failRouteLists = true; // a lista do dia falha durante a conferência
      container(tester).invalidate(todayRoutesProvider);
      await verify(tester);
      for (final label in ['Criar rota e adicionar', 'Adicionar à rota']) {
        if (find.text(label).evaluate().isNotEmpty) {
          await reveal(tester, find.text(label));
          expect(onPressed(tester, label), isNull, reason: 'sem a lista, o destino na tela não é conhecido');
        }
      }
      expect(find.text('Não deu para carregar as rotas de hoje.'), findsOneWidget);

      backend.failRouteLists = false;
      await tapText(tester, 'Tentar de novo');
      expect(find.text('Manhã'), findsWidgets);
      await tapText(tester, 'Adicionar à rota');
      expect(commits(server).single.path, '/api/v1/routes/r1/imports/batch-1/commit');
      expect(calls(server, 'POST', '/api/v1/routes'), isEmpty);
    });

    testWidgets('A criada e associação falhou: escolher "Nova rota" cria outra rota, com outra chave', (tester) async {
      var failCommit = true;
      backend.override = (r) async => failCommit && r.path.endsWith('/commit') ? problem(503, 'UNAVAILABLE') : null;
      final server = await pumpHome(tester);
      await pasteAndReview(tester, 'Rua A, 1');
      await verify(tester);
      await tapText(tester, 'Criar rota e adicionar');
      failCommit = false;

      await tapText(tester, 'Conferi as linhas'); // o servidor encerrou a tentativa: a lista pede nova conferência
      await tapText(tester, 'Nova rota de hoje');
      await tapText(tester, 'Criar rota e adicionar');
      final created = calls(server, 'POST', '/api/v1/routes').toList();
      expect(created, hasLength(2), reason: 'a escolha explícita inicia outra intenção');
      expect(created[0].headers['Idempotency-Key'], isNot(created[1].headers['Idempotency-Key']));
      expect(commits(server).last.path, '/api/v1/routes/route-3/imports/batch-1/commit');
    });

    testWidgets('rota escolhida arquivada em outro aparelho: exige nova escolha, sem trocar em silêncio', (
      tester,
    ) async {
      addRoute('r1', 'Manhã');
      addRoute('r2', 'Tarde');
      final server = await pumpHome(tester);
      await pasteAndReview(tester, 'Rua A, 1');
      await verify(tester);
      await tapText(tester, 'Tarde');

      backend.routes.removeWhere((r) => r['id'] == 'r2'); // arquivada em outro aparelho
      container(tester).invalidate(todayRoutesProvider);
      await tester.pumpAndSettle();
      await reveal(tester, find.text('Adicionar à rota'));
      expect(onPressed(tester, 'Adicionar à rota'), isNull, reason: 'não troca para "Manhã" sozinho');
      expect(find.text('A rota escolhida não está mais disponível. Escolha o destino de novo.'), findsOneWidget);
      expect(commits(server), isEmpty);
    });

    testWidgets('troca de dia durante a conferência exige escolher o destino de novo', (tester) async {
      addRoute('r1', 'Manhã');
      final server = await pumpHome(tester);
      await pasteAndReview(tester, 'Rua A, 1');
      await verify(tester);
      await tapText(tester, 'Manhã');

      now = DateTime(2026, 12, 18, 0, 5);
      backgroundAndBack(tester);
      await tester.pumpAndSettle();
      await reveal(tester, find.text('Criar rota e adicionar'));
      expect(onPressed(tester, 'Criar rota e adicionar'), isNull, reason: 'não cria rota do dia 18 sem escolha');
      expect(find.text('A rota escolhida não está mais disponível. Escolha o destino de novo.'), findsOneWidget);
      expect(calls(server, 'POST', '/api/v1/routes'), isEmpty);
    });
  });

  group('3. sucesso limpa os endereços', () {
    Future<void> confirmNew(WidgetTester tester) async {
      await pasteAndReview(tester, 'Rua A, 1');
      await verify(tester);
      await tapText(tester, 'Criar rota e adicionar');
      expect(find.text('1 encomenda adicionada à Rota 17/12/2026'), findsOneWidget);
    }

    void expectNoDraft(WidgetTester tester) {
      final s = entry(tester);
      expect(s.text, isEmpty);
      expect(s.batch, isNull);
      expect(s.hasDraft, isFalse);
    }

    testWidgets('antes de qualquer toque o rascunho já está vazio', (tester) async {
      await pumpHome(tester);
      await confirmNew(tester);
      expectNoDraft(tester);
    });

    for (final exit in ['seta', 'voltar nativo', 'Voltar ao início']) {
      testWidgets('saída por $exit: nova colagem começa vazia', (tester) async {
        await pumpHome(tester);
        await confirmNew(tester);
        switch (exit) {
          case 'seta':
            await tester.tap(find.byType(BackButton));
          case 'voltar nativo':
            await tester.binding.handlePopRoute();
          default:
            await tester.tap(find.text('Voltar ao início'));
        }
        await tester.pumpAndSettle();
        expect(location(tester), AppRoutes.home);
        expect(find.text('Endereços em conferência'), findsNothing);
        await openPaste(tester);
        expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
      });
    }

    testWidgets('conclusão com a tela fora de foco também limpa', (tester) async {
      backend.override = (r) async {
        if (r.path.endsWith('/commit')) {
          await Future<void>.delayed(const Duration(seconds: 2));
        }
        return null;
      };
      await pumpHome(tester);
      await pasteAndReview(tester, 'Rua A, 1');
      await verify(tester);
      await reveal(tester, find.text('Criar rota e adicionar'));
      await tester.tap(find.text('Criar rota e adicionar'));
      await tester.pump();
      for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      await tester.pump(const Duration(seconds: 3));
      for (final s in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      await tester.pumpAndSettle();
      expect(entry(tester).phase, EntryPhase.done);
      expectNoDraft(tester);
    });

    testWidgets('troca de conta com resposta atrasada não traz o rascunho de volta', (tester) async {
      backend.override = (r) async {
        if (r.path.endsWith('/commit')) {
          await Future<void>.delayed(const Duration(seconds: 2));
        }
        return null;
      };
      await pumpHome(tester);
      await pasteAndReview(tester, 'Rua A, 1');
      await verify(tester);
      await reveal(tester, find.text('Criar rota e adicionar'));
      await tester.tap(find.text('Criar rota e adicionar'));
      await tester.pump();
      await store.start(const SessionTokens(accessToken: 'b', refreshToken: 'rb'));
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expectNoDraft(tester);
      expect(entry(tester).outcome, isNull, reason: 'o resultado era da outra conta');
    });
  });

  group('4. nova tentativa de localização', () {
    Future<FakeAdapter> failedLocation(WidgetTester tester) async {
      backend.finalGeo = (_) => 'FAILED';
      final server = await pumpHome(tester);
      await pasteAndReview(tester, 'Rua A, 1');
      await verify(tester);
      expect(find.text('Tentar localizar de novo'), findsOneWidget);
      return server;
    }

    Iterable<RequestOptions> retries(FakeAdapter server) =>
        server.requests.where((r) => r.path.endsWith('/geocoding/retry'));

    testWidgets('dois toques rápidos enviam um pedido só', (tester) async {
      final server = await failedLocation(tester);
      backend.override = (r) async {
        if (r.path.endsWith('/geocoding/retry')) {
          await Future<void>.delayed(const Duration(seconds: 1));
        }
        return null;
      };
      await reveal(tester, find.text('Tentar localizar de novo'));
      await tester.tap(find.text('Tentar localizar de novo'));
      await tester.pump();
      await tester.tap(find.text('Tentar localizar de novo'), warnIfMissed: false);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(retries(server), hasLength(1));
    });

    testWidgets('falha e depois nova tentativa', (tester) async {
      final server = await failedLocation(tester);
      var fail = true;
      backend.override = (r) async => fail && r.path.endsWith('/geocoding/retry') ? problem(503, 'UNAVAILABLE') : null;
      await tapText(tester, 'Tentar localizar de novo');
      expect(find.text('Serviço temporariamente indisponível. Tente de novo em instantes.'), findsOneWidget);
      fail = false;
      await tapText(tester, 'Tentar localizar de novo');
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      await tester.pumpAndSettle();
      expect(retries(server), hasLength(2));
      expect(find.text('Tudo pronto'), findsOneWidget);
    });

    testWidgets('descarte durante a espera: a resposta antiga não volta', (tester) async {
      await failedLocation(tester);
      backend.override = (r) async {
        if (r.path.endsWith('/geocoding/retry')) {
          await Future<void>.delayed(const Duration(seconds: 1));
        }
        return null;
      };
      await reveal(tester, find.text('Tentar localizar de novo'));
      await tester.tap(find.text('Tentar localizar de novo'));
      await tester.pump();
      container(tester).read(addressEntryProvider.notifier).discard();
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(entry(tester).batch, isNull);
      expect(entry(tester).hasDraft, isFalse);
    });
  });

  group('5. correções reaproveitam o lote', () {
    Iterable<RequestOptions> imports(FakeAdapter server) => calls(server, 'POST', '/api/v1/imports');

    testWidgets('remover e corrigir linhas na conferência usam o mesmo lote', (tester) async {
      backend.reviewIssues = {2: 'MISSING_NUMBER'};
      final server = await pumpHome(tester);
      await pasteAndReview(tester, 'Rua A, 1\nRua B\nRua C, 3');
      await verify(tester);
      expect(find.text('Há pendências para resolver'), findsOneWidget);

      // Corrige a linha 2 pelo texto, no mesmo lote.
      await tapText(tester, 'Rua B');
      await tester.tap(find.text('Corrigir endereço'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Rua B, 2');
      await tester.tap(find.text('Salvar'));
      await tester.pumpAndSettle();
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      await tester.pumpAndSettle();
      // Remove a linha 3, no mesmo lote.
      await tapText(tester, 'Rua C, 3');
      await tester.tap(find.text('Remover'));
      await tester.pumpAndSettle();

      expect(imports(server), hasLength(1), reason: 'nenhum lote novo');
      final puts = server.requests.where((r) => r.method == 'PUT').map((r) => r.path).toList();
      expect(puts, ['/api/v1/imports/batch-1/lines/2', '/api/v1/imports/batch-1/lines/3']);
      expect(find.text('Tudo pronto'), findsOneWidget);
      expect(entry(tester).text, 'Rua A, 1\nRua B, 2', reason: 'o rascunho acompanha o lote');
      await tapText(tester, 'Criar rota e adicionar');
      expect(find.text('2 encomendas adicionadas à Rota 17/12/2026'), findsOneWidget);
    });

    testWidgets('limite de listas abertas: explica e preserva o rascunho', (tester) async {
      backend.maxOpenBatches = 0;
      final server = await pumpHome(tester);
      await pasteAndReview(tester, 'Rua A, 1');
      await reveal(tester, find.text('Verificar endereços'));
      await tester.tap(find.text('Verificar endereços'));
      await tester.pumpAndSettle();
      expect(find.text('Há muitas listas abertas sem uso. Aguarde ou use as pendentes.'), findsOneWidget);
      expect(entry(tester).text, 'Rua A, 1');
      expect(imports(server), hasLength(1));
    });
  });

  // CTO REVIEW 013-R1, item 1: com o resultado da confirmação em dúvida, o lote não muda nem vira outra lista.
  group('6. lote possivelmente já usado', () {
    const consult = 'Conferir de novo';
    late bool getDown;
    late bool commitLost;

    /// O servidor grava na rota e a resposta se perde ([commitLost]); as consultas do lote falham ([getDown]).
    setUp(() {
      getDown = true;
      commitLost = true;
      addRoute('route-a', 'Rota A');
      backend.override = (r) async {
        if (r.path.endsWith('/commit') && commitLost) {
          await backend.handleDefault(r);
          throw timeout(r);
        }
        if (getDown && (r.method == 'GET' && r.path.startsWith('/api/v1/imports/') || isRecovery(r))) {
          throw timeout(r);
        }
        return null;
      };
    });

    Future<FakeAdapter> confirmToA(WidgetTester tester, {bool alreadyCommitted = false}) async {
      final server = await pumpHome(tester);
      await pasteAndReview(tester, 'Rua A, 1\nRua B, 2');
      getDown = false;
      await verify(tester);
      getDown = true;
      if (alreadyCommitted) {
        // Variante: o servidor responde 409, porque outra tentativa já valeu, e não sabe de quem ela é.
        commitLost = false;
        backend.batches.values.single['committedRouteId'] = 'route-a';
      }
      await tapText(tester, 'Adicionar à rota');
      return server;
    }

    void expectLocked(WidgetTester tester, FakeAdapter server) {
      final s = entry(tester);
      expect(s.batch?.id, 'batch-1');
      expect(s.preview.lines.map((l) => l.text), ['Rua A, 1', 'Rua B, 2']);
      expect(s.target, const ExistingRouteTarget('route-a'));
      expect(s.acceptsScans, isFalse);
      expect(commits(server), hasLength(1));
      expect(calls(server, 'POST', '/api/v1/imports'), hasLength(1));
      expect(calls(server, 'POST', '/api/v1/routes'), isEmpty);
    }

    for (final already in [false, true]) {
      final how = already ? '409 já usado' : 'resposta perdida';
      testWidgets('$how e consulta fora do ar: nada edita, reenvia ou troca o destino', (tester) async {
        final server = await confirmToA(tester, alreadyCommitted: already);
        expectLocked(tester, server);
        final c = container(tester).read(addressEntryProvider.notifier);
        c
          ..setText('Rua Nova, 9')
          ..appendLine('Rua Nova, 9')
          ..replaceLine(0, 'Rua Nova, 9')
          ..removeLine(0)
          ..chooseExisting('route-b')
          ..chooseNew(now)
          ..clearTarget();
        expect(c.appendScanned(['Rua Nova, 9']), isFalse);
        for (final action in [
          c.submit(),
          c.confirm(DateTime(2026, 12, 17)),
          c.correctLine(1, 'Rua Nova, 9'),
          c.retryGeocoding(),
        ]) {
          unawaited(action);
          await tester.pumpAndSettle();
        }
        await tester.pumpAndSettle();
        expectLocked(tester, server);
      });

      testWidgets('$how: a tela só oferece conferir; colar, digitar e ler avisam, também pela Home', (tester) async {
        final server = await confirmToA(tester, alreadyCommitted: already);
        expect(find.text('Corrigir no texto', skipOffstage: false), findsNothing);
        expect(find.text('Adicionar à rota', skipOffstage: false), findsNothing);
        await reveal(tester, find.text(consult));
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        for (final item in ['Colar lista', 'Digitar endereço', 'Ler etiqueta']) {
          await reveal(tester, find.text('Adicionar parada'));
          await tester.tap(find.text('Adicionar parada'));
          await tester.pumpAndSettle();
          await tester.tap(find.widgetWithText(MenuItemButton, item));
          await tester.pumpAndSettle();
          expect(find.byType(TextField), findsNothing, reason: item);
          expect(find.text('Revisar lista'), findsOneWidget, reason: item);
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expectLocked(tester, server);
        }
      });

      testWidgets('$how: conferir mostra a rota A uma vez, sem reenviar', (tester) async {
        final server = await confirmToA(tester, alreadyCommitted: already);
        await tapText(tester, consult);
        expectLocked(tester, server);
        getDown = false;
        final before = recoveries(server).length;
        await reveal(tester, find.text(consult));
        await tester.tap(find.text(consult));
        await tester.tap(find.text(consult), warnIfMissed: false);
        await tester.pumpAndSettle();
        expect(recoveries(server).length, before + 1, reason: 'uma consulta por vez');
        if (already) {
          // Autoria desconhecida: mostra o vínculo real, sem anunciar sucesso desta confirmação.
          expect(entry(tester).outcome, isNull);
          expect(entry(tester).linkedRoute?.id, 'route-a');
        } else {
          expect(entry(tester).phase, EntryPhase.done);
          expect(entry(tester).outcome?.routeId, 'route-a');
          expect(entry(tester).outcome?.reconciled, isTrue);
          expect(entry(tester).hasDraft, isFalse);
        }
        expect(commits(server), hasLength(1));
        expect(backend.batches, hasLength(1));
      });
    }

    testWidgets('servidor encerra a tentativa: volta a editar e confirmar, no mesmo lote', (tester) async {
      final server = await confirmToA(tester);
      undoCommit(); // a gravação não valeu
      getDown = false;
      commitLost = false;
      await tapText(tester, consult);
      expect(entry(tester).acceptsScans, isTrue);
      expect(entry(tester).confirmable, isFalse, reason: 'a lista pede nova conferência');
      expect(find.textContaining('o pedido anterior não vale mais'), findsOneWidget);
      await tapText(tester, 'Conferi as linhas');
      await reveal(tester, find.text('Corrigir no texto'));
      await tapText(tester, 'Adicionar à rota');
      expect(entry(tester).phase, EntryPhase.done);
      expect(commits(server), hasLength(2));
      expect(backend.batches, hasLength(1));
    });

    testWidgets('lote confirmado em outra rota: informa a rota real, sem sucesso em A nem linhas de volta', (
      tester,
    ) async {
      final server = await confirmToA(tester);
      addRoute('route-b', 'Rota do outro aparelho');
      backend.batches.values.single['committedRouteId'] = 'route-b';
      backend.commitIntents['batch-1'] = 'commit-outro-aparelho|route-b|0|REJECT';
      getDown = false;
      await tapText(tester, consult);
      expect(entry(tester).phase, isNot(EntryPhase.done));
      expect(entry(tester).outcome, isNull);
      await reveal(tester, find.textContaining('Rota do outro aparelho'));
      expect(find.text('Corrigir no texto', skipOffstage: false), findsNothing);
      container(tester).read(addressEntryProvider.notifier).setText('Rua A, 1');
      expect(entry(tester).batch?.id, 'batch-1');
      await tapText(tester, 'Encerrar esta lista');
      expect(entry(tester).hasDraft, isFalse);
      expect(commits(server), hasLength(1));
      expect(backend.batches, hasLength(1));
    });

    testWidgets('outro aparelho já confirmou: corrigir uma linha ou consultar mostra o vínculo e bloqueia', (
      tester,
    ) async {
      final server = await pumpHome(tester);
      await pasteAndReview(tester, 'Rua A, 1\nRua B, 2');
      getDown = false;
      await verify(tester);
      addRoute('route-b', 'Rota do outro aparelho');
      backend.batches.values.single['committedRouteId'] = 'route-b';
      final c = container(tester).read(addressEntryProvider.notifier);
      backend.override = (r) async => r.method == 'PUT'
          ? problem(409, 'IMPORT_ALREADY_COMMITTED')
          : r.method == 'GET' && r.path.startsWith('/api/v1/imports/') && getDown
          ? throw timeout(r)
          : null;
      getDown = true;
      unawaited(c.correctLine(1, 'Rua A, 11'));
      await tester.pumpAndSettle();
      c.setText('Rua Nova, 9');
      expect(entry(tester).batch?.id, 'batch-1', reason: 'erro de consulta não prova que o lote está livre');
      getDown = false;
      await tapText(tester, consult);
      await reveal(tester, find.textContaining('Rota do outro aparelho'));
      expect(entry(tester).outcome, isNull);
      c.setText('Rua Nova, 9');
      expect(entry(tester).batch?.id, 'batch-1');
      expect(commits(server), isEmpty);
    });

    testWidgets('descartar com dúvida avisa do risco de duplicar', (tester) async {
      await confirmToA(tester);
      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();
      expect(find.textContaining('podem ficar duplicadas'), findsOneWidget);
      await tester.tap(find.text('Descartar').last);
      await tester.pumpAndSettle();
      expect(entry(tester).hasDraft, isFalse);
    });

    testWidgets('troca de conta durante a consulta: a resposta atrasada não conclui nada', (tester) async {
      await confirmToA(tester);
      final gate = Completer<void>();
      backend.override = (r) async {
        if (isRecovery(r)) {
          await gate.future;
        }
        return null;
      };
      await reveal(tester, find.text(consult));
      await tester.tap(find.text(consult));
      await tester.pump();
      await store.start(const SessionTokens(accessToken: 'b', refreshToken: 'rb'));
      await tester.pump();
      gate.complete();
      await tester.pumpAndSettle();
      expect(entry(tester).phase, EntryPhase.editing);
      expect(entry(tester).hasDraft, isFalse);
      expect(entry(tester).outcome, isNull);
    });

    testWidgets('colar aberto enquanto a confirmação termina: as linhas já usadas não voltam', (tester) async {
      final gate = Completer<void>();
      final server = await pumpHome(tester);
      await pasteAndReview(tester, 'Rua A, 1');
      getDown = false;
      await verify(tester);
      backend.override = (r) async {
        if (r.path.endsWith('/commit')) {
          await gate.future;
        }
        return null;
      };
      await reveal(tester, find.text('Adicionar à rota'));
      await tester.tap(find.text('Adicionar à rota'));
      await tester.pump();
      container(tester).read(routerProvider).go(AppRoutes.entryPaste);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      gate.complete();
      await tester.pumpAndSettle();
      expect(entry(tester).phase, EntryPhase.done);
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
      expect(commits(server), hasLength(1));
    });
  });

  // ADR-0011 (US-1218): a tentativa leva a versão conferida, e só a recuperação dela decide o resultado incerto.
  group('7. tentativa vinculada à versão', () {
    const consult = 'Conferir de novo';

    /// Resposta da recuperação (null: o servidor falso responde).
    Future<ResponseBody> Function(RequestOptions r)? recovery;

    setUp(() {
      recovery = null;
      addRoute('route-a', 'Rota A');
    });

    /// Confirma e o pedido fica no caminho: não chega ao servidor, e o app desiste de esperar. Devolve o pedido.
    Future<(FakeAdapter, RequestOptions)> confirmWithoutArriving(WidgetTester tester) async {
      final server = await pumpHome(tester);
      await pasteAndReview(tester, 'Rua A, 1\nRua B, 2');
      await verify(tester);
      backend.override = (r) async => r.path.endsWith('/commit')
          ? throw timeout(r)
          : isRecovery(r)
          ? await recovery?.call(r)
          : null;
      await tapText(tester, 'Adicionar à rota');
      return (server, commits(server).last);
    }

    Map<String, Object?> body(RequestOptions r) =>
        (r.data is String ? jsonDecode(r.data as String) : r.data) as Map<String, Object?>;

    testWidgets('pedido atrasado: a recuperação encerra V, e o pedido que chega depois não grava', (tester) async {
      final (server, late) = await confirmWithoutArriving(tester);
      final recovered = recoveries(server).single;
      expect(late.queryParameters['version'], 0);
      expect(recovered.path, '/api/v1/imports/batch-1/commit-recovery');
      expect(recovered.headers['Idempotency-Key'], late.headers['Idempotency-Key']);
      expect(body(recovered), {'routeId': 'route-a', 'version': 0, 'onDuplicateParcel': 'REJECT'});
      expect(late.queryParameters['onDuplicateParcel'], 'REJECT');
      expect(entry(tester).attempt, isNull);
      expect(entry(tester).draftLocked, isFalse);
      expect(entry(tester).confirmable, isFalse);
      expect(commits(server), hasLength(1), reason: 'nada é reenviado sozinho');

      final refused = await backend.handleDefault(late); // a tentativa antiga chega agora
      expect(refused.statusCode, 409);
      expect(backend.batches['batch-1']!['committedRouteId'], isNull);

      backend.override = null;
      await tapText(tester, 'Conferi as linhas');
      await tapText(tester, 'Adicionar à rota');
      expect(entry(tester).phase, EntryPhase.done);
      expect(commits(server).last.queryParameters['version'], 1);
      expect(commits(server).last.headers['Idempotency-Key'], isNot(late.headers['Idempotency-Key']));
      expect(backend.routes.single['parcels'], 2);
    });

    testWidgets('sessão vencida ao confirmar: nada é reenviado, e só um novo toque envia', (tester) async {
      final server = await pumpHome(tester);
      await pasteAndReview(tester, 'Rua A, 1\nRua B, 2');
      await verify(tester);
      backend.override = (r) async => r.path.endsWith('/commit') ? problem(401, 'UNAUTHORIZED') : null;
      await tapText(tester, 'Adicionar à rota');
      expect(commits(server), hasLength(1));
      expect(recoveries(server), isEmpty, reason: 'a recusa é certa: não há o que recuperar');
      expect(find.text('A lista ainda não entrou na rota. Toque em adicionar de novo.'), findsOneWidget);
      expect(entry(tester).attempt, isNull);
      expect(entry(tester).confirmable, isTrue);

      backend.override = null;
      await tapText(tester, 'Adicionar à rota');
      expect(entry(tester).phase, EntryPhase.done);
      expect(backend.routes.single['parcels'], 2);
    });

    final inconclusive = <String, Future<ResponseBody> Function(RequestOptions)>{
      'sem rede': (r) async => throw DioException(requestOptions: r, type: DioExceptionType.connectionError),
      '404': (_) async => problem(404, 'NOT_FOUND'),
      '409 de versão': (_) async => problem(409, 'VERSION_CONFLICT'),
      '503 sem resultado': (_) async => problem(503, 'COMMIT_STATUS_UNKNOWN'),
      'resposta incompleta': (_) async => jsonBody(200, {'outcome': 'NOT_APPLIED'}),
      'lote certo sem versão nem linhas': (_) async => jsonBody(200, {
        'outcome': 'NOT_APPLIED',
        'batch': {'id': 'batch-1'},
      }),
      'versão original ainda válida': (_) async => jsonBody(200, {
        'outcome': 'NOT_APPLIED',
        'batch': {...backend.batches['batch-1']!, 'version': 0},
      }),
      'versão avançada sem linhas': (_) async => jsonBody(200, {
        'outcome': 'NOT_APPLIED',
        'batch': {'id': 'batch-1', 'version': 1},
      }),
      'destino no envelope contradiz a negativa': (_) async => jsonBody(200, {
        'outcome': 'NOT_APPLIED',
        'committedRouteId': 'route-a',
        'batch': {...backend.batches['batch-1']!, 'version': 1},
      }),
      'autoria própria com destino divergente': (_) async {
        if (!backend.routes.any((r) => r['id'] == 'route-b')) {
          addRoute('route-b', 'Rota B');
        }
        return jsonBody(200, {
          'outcome': 'COMMITTED',
          'attempt': 'OWN',
          'committedRouteId': 'route-b',
          'batch': {...backend.batches['batch-1']!, 'version': 1, 'committedRouteId': 'route-b'},
        });
      },
      'outro lote': (_) async => jsonBody(200, {
        'outcome': 'NOT_APPLIED',
        'batch': {'id': 'batch-9', 'version': 1, 'lines': <Object?>[]},
      }),
      'resultado desconhecido': (_) async => jsonBody(200, {
        'outcome': 'TALVEZ',
        'batch': {'id': 'batch-1', 'version': 1, 'lines': <Object?>[]},
      }),
    };
    for (final MapEntry(key: name, value: answer) in inconclusive.entries) {
      testWidgets('recuperação inconclusiva ($name): segue bloqueado, com a mesma tentativa', (tester) async {
        recovery = answer;
        final (server, late) = await confirmWithoutArriving(tester);
        final c = container(tester).read(addressEntryProvider.notifier);
        final attempt = entry(tester).attempt;
        // Consultar o lote mostraria "aberto"; isso não libera nada, e por isso nem é feito.
        final reads = calls(server, 'GET', '/api/v1/imports/batch-1').length;
        unawaited(c.refresh());
        await tester.pumpAndSettle();
        unawaited(c.resyncBatch());
        await tester.pumpAndSettle();
        c.setText('Rua Nova, 9');
        expect(entry(tester).batch?.id, 'batch-1');
        expect(entry(tester).attempt, same(attempt));
        expect(entry(tester).draftLocked, isTrue);
        expect(find.text('Adicionar à rota', skipOffstage: false), findsNothing);
        expect(calls(server, 'GET', '/api/v1/imports/batch-1'), hasLength(reads));
        expect(recoveries(server), hasLength(3));
        expect(recoveries(server).map((r) => r.headers['Idempotency-Key']).toSet(), {late.headers['Idempotency-Key']});
        expect(commits(server), hasLength(1));

        recovery = null;
        await tapText(tester, consult);
        expect(entry(tester).draftLocked, isFalse);
        expect(entry(tester).batch?.version, 1);
      });
    }

    testWidgets('outro aparelho mudou a lista: a versão conferida não é trocada em silêncio', (tester) async {
      final server = await pumpHome(tester);
      await pasteAndReview(tester, 'Rua A, 1\nRua B, 2');
      await verify(tester);
      final batch = backend.batches['batch-1']!;
      ((batch['lines']! as List)[1] as Map)
        ..['fields'] = {'street': 'Rua C', 'number': '3'}
        ..['resolution'] = 'FIXED';
      batch['version'] = 1;
      await tapText(tester, 'Adicionar à rota');
      expect(batch['committedRouteId'], isNull);
      expect(entry(tester).attempt, isNull);
      expect(entry(tester).preview.lines.last.text, contains('Rua C'));
      expect(entry(tester).confirmable, isFalse);
      expect(commits(server), hasLength(1));
      await tapText(tester, 'Conferi as linhas');
      await tapText(tester, 'Adicionar à rota');
      expect(commits(server).map((r) => r.queryParameters['version']), [0, 1]);
      expect(entry(tester).phase, EntryPhase.done);
    });

    testWidgets('chave já usada com outros dados: só mostra a rota em que o lote está', (tester) async {
      recovery = (_) async => problem(409, 'IDEMPOTENCY_KEY_REUSED');
      final (server, _) = await confirmWithoutArriving(tester);
      expect(entry(tester).draftLocked, isTrue, reason: 'o lote ainda aparece aberto: contradição não libera');
      addRoute('route-b', 'Rota B');
      backend.batches['batch-1']!['committedRouteId'] = 'route-b';
      await tapText(tester, consult);
      expect(entry(tester).linkedRoute?.id, 'route-b');
      expect(entry(tester).outcome, isNull);
      expect(commits(server), hasLength(1));
    });

    testWidgets('resposta atrasada da recuperação não mexe na lista nova', (tester) async {
      final gate = Completer<void>();
      recovery = (r) async {
        await gate.future;
        return backend.handleDefault(r);
      };
      final server = await pumpHome(tester);
      await pasteAndReview(tester, 'Rua A, 1');
      await verify(tester);
      backend.override = (r) async => r.path.endsWith('/commit')
          ? throw timeout(r)
          : isRecovery(r)
          ? await recovery!(r)
          : null;
      await reveal(tester, find.text('Adicionar à rota'));
      await tester.tap(find.text('Adicionar à rota'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(recoveries(server), hasLength(1));
      final c = container(tester).read(addressEntryProvider.notifier)..discard(); // descarte explícito
      c.setText('Rua Nova, 9');
      gate.complete();
      await tester.pumpAndSettle();
      expect(entry(tester).text, 'Rua Nova, 9');
      expect((entry(tester).batch, entry(tester).decisionNotice), (null, null));
    });
  });
}
