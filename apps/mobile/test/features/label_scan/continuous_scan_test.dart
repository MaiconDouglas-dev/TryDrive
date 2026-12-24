import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:delivery_intelligence/core/session/token_store.dart';
import 'package:delivery_intelligence/features/address_entry/application/address_entry_controller.dart';
import 'package:delivery_intelligence/features/label_scan/application/scan_session.dart';
import 'package:delivery_intelligence/features/label_scan/data/label_scan_device.dart';
import 'package:delivery_intelligence/features/routes/application/home_providers.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/app_harness.dart';
import '../../support/fake_adapter.dart';
import '../../support/fake_delivery_backend.dart';
import '../../support/label_fakes.dart';

/// Leitura contínua de etiquetas (ciclo 3.2.3, CTO REVIEW 013). Câmera, OCR e servidor falsos; dados sintéticos.
List<String> label(int n) => [
  'DESTINATARIO', 'Nome: Maria Sintetica', 'CPF 000.000.000-00', 'Rua Teste, $n', 'Bairro: Centro', //
  'Cidade Teste - SP', '01310-100',
];

String line(int n) =>
    'Logradouro: Rua Teste | Número: $n | Bairro: Centro | Cidade: Cidade Teste | UF: SP | CEP: 01310100';

void main() {
  late FakeDeliveryBackend backend;
  late FakeCameras cameras;
  late FakeOcr ocr;
  late Directory dir;
  late InMemoryTokenStore store;
  late int maxStops;

  setUp(() {
    backend = FakeDeliveryBackend();
    maxStops = 500;
    backend.override = (r) async => r.path == '/api/v1/me/entitlements'
        ? jsonBody(200, {
            'entitlements': {'route.max_stops': maxStops},
          })
        : null;
    dir = Directory.systemTemp.createTempSync('continuous_scan_test');
    cameras = FakeCameras(dir);
    ocr = FakeOcr();
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<FakeAdapter> pump(
    WidgetTester tester, {
    String draft = '',
    Size size = const Size(390, 844),
    double textScale = 1,
  }) async {
    final server = await pumpApp(
      tester,
      store: store = InMemoryTokenStore(testTokens),
      size: size,
      textScale: textScale,
      overrides: [
        clockProvider.overrideWithValue(() => DateTime(2026, 12, 17, 10)),
        labelOcrProvider.overrideWithValue(ocr),
        labelCameraFactoryProvider.overrideWithValue(() => FakeCamera(cameras)),
      ],
      server: backend.handle,
    );
    if (draft.isNotEmpty) {
      ProviderScope.containerOf(tester.element(find.byType(Scaffold).first))
          .read(addressEntryProvider.notifier)
          .setText(draft);
      await tester.pumpAndSettle();
    }
    return server;
  }

  ProviderContainer scope(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
  List<String> draftLines(WidgetTester tester) =>
      scope(tester).read(addressEntryProvider).preview.lines.map((l) => l.text).toList();
  int sessionCount(WidgetTester tester) => scope(tester).read(scanSessionProvider).length;

  Future<void> reveal(WidgetTester tester, String text) async {
    if (find.text(text).evaluate().isEmpty) {
      tester.state<ScrollableState>(find.byType(Scrollable).last).position.jumpTo(0);
      await tester.pump();
    }
    if (find.text(text).evaluate().isEmpty) {
      await tester.scrollUntilVisible(find.text(text), 150, scrollable: find.byType(Scrollable).last);
    }
    await tester.ensureVisible(find.text(text).last);
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await reveal(tester, text);
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  Future<bool> enabled(WidgetTester tester, String text) async {
    await reveal(tester, text);
    final button = find.ancestor(
      of: find.text(text).last,
      matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
    );
    return tester.widget<ButtonStyleButton>(button.first).onPressed != null;
  }

  Future<void> read(WidgetTester tester, List<String> lines) async {
    ocr.lines = lines;
    await tap(tester, 'Ler');
  }

  Future<void> readAndNext(WidgetTester tester, int n) async {
    await read(tester, label(n));
    await tap(tester, 'Adicionar e ler próxima');
  }

  /// Roda uma ação do controlador sem travar o relógio simulado.
  Future<void> settle(WidgetTester tester, Future<void> action) async {
    unawaited(action);
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
  }

  Iterable<RequestOptions> imports(FakeAdapter server) =>
      server.requests.where((r) => r.path.startsWith('/api/v1/imports'));

  void lifecycle(WidgetTester tester, List<AppLifecycleState> states) =>
      states.forEach(tester.binding.handleAppLifecycleStateChanged);
  const away = [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused];
  const back = [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed];

  testWidgets('2 anteriores + 3 leituras − 1 desfeita = 4 em ordem; foto só com toque; um POST só ao verificar', (
    tester,
  ) async {
    final server = await pump(tester, draft: 'Rua Antiga, 1\nRua Antiga, 2');
    await tap(tester, 'Ler etiqueta');
    for (final (i, n) in [10, 20, 30].indexed) {
      await readAndNext(tester, n);
      expect(ocr.seen, hasLength(i + 1), reason: 'câmera pronta não fotografa sozinha');
      expect(find.text('${i + 3} encomendas na lista'), findsOneWidget);
      expect(find.text('Última: Rua Teste, $n'), findsOneWidget);
    }
    await tap(tester, 'Desfazer');
    expect(find.text('Última: Rua Teste, 20'), findsOneWidget);
    expect(draftLines(tester), hasLength(2), reason: 'a sessão fica fora do rascunho até integrar');
    await tap(tester, 'Revisar lista');
    expect(draftLines(tester), ['Rua Antiga, 1', 'Rua Antiga, 2', line(10), line(20)]);
    expect(sessionCount(tester), 0);
    expect(imports(server), isEmpty);
    await tap(tester, 'Verificar endereços');
    final post = imports(server).where((r) => r.method == 'POST').single;
    expect(jsonDecode(post.data is String ? post.data as String : jsonEncode(post.data)), {
      'source': 'PASTE',
      'text': ['Rua Antiga, 1', 'Rua Antiga, 2', line(10), line(20)].join('\n'),
    });
    expect(server.requests.where((r) => '${r.uri} ${r.data}'.contains(RegExp('Maria|000.000|CAP_'))), isEmpty);
    expect(cameras.captures.every((p) => !File(p).existsSync()), isTrue);
  });

  testWidgets('sair oferece continuar, revisar ou descartar; descartar preserva as duas anteriores', (tester) async {
    await pump(tester, draft: 'Rua Antiga, 1\nRua Antiga, 2');
    await tap(tester, 'Ler etiqueta');
    await readAndNext(tester, 10);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('1 encomenda nova'), findsOneWidget);
    await tap(tester, 'Continuar lendo');
    expect(find.text('Ler'), findsOneWidget);
    await readAndNext(tester, 20);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap(tester, 'Descartar as 2 novas');
    expect(draftLines(tester), ['Rua Antiga, 1', 'Rua Antiga, 2']);
    expect(sessionCount(tester), 0);
    expect(find.text('Ler'), findsNothing);
    expect(cameras.closed, cameras.opened);
  });

  testWidgets('mesmo endereço: avisa, exige escolha, e o toque duplo não cria uma terceira', (tester) async {
    await pump(tester);
    await tap(tester, 'Ler etiqueta');
    await readAndNext(tester, 10);
    await read(tester, label(10));
    expect(find.text('Este endereço parece já estar na lista. Adicione só se for outra encomenda.'), findsOneWidget);
    expect(await enabled(tester, 'Adicionar e ler próxima'), isFalse);
    expect(await enabled(tester, 'Adicionar à lista'), isFalse);
    await tap(tester, 'É outra encomenda');
    await reveal(tester, 'Adicionar e ler próxima');
    await tester.tap(find.text('Adicionar e ler próxima'));
    await tester.tap(find.text('Adicionar e ler próxima'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(sessionCount(tester), 2);
    expect(cameras.maxLive, 1);
    await tap(tester, 'Revisar lista');
    expect(draftLines(tester), [line(10), line(10)]);
  });

  testWidgets('falha na sétima preserva as seis; dá para tentar de novo, digitar ou revisar', (tester) async {
    await pump(tester);
    await tap(tester, 'Ler etiqueta');
    for (var n = 1; n <= 6; n++) {
      await readAndNext(tester, n);
    }
    ocr.fail = true;
    await tap(tester, 'Ler');
    expect(find.text('A leitura falhou. Tente de novo ou digite o endereço.'), findsOneWidget);
    expect(find.text('6 encomendas na lista'), findsOneWidget);
    cameras.issue = CameraIssue.denied;
    await tap(tester, 'Ler novamente');
    expect(find.textContaining('Sem acesso à câmera'), findsOneWidget);
    await reveal(tester, 'Revisar lista');
    // Digitar no meio da sequência volta para ela, com o endereço para conferir.
    await tap(tester, 'Digitar endereço');
    await tester.enterText(find.byType(TextField).at(0), 'Rua Digitada');
    await tester.enterText(find.byType(TextField).at(1), '7');
    await tester.enterText(find.byType(TextField).at(4), 'Cidade Teste');
    await reveal(tester, 'UF');
    await tester.enterText(find.widgetWithText(TextField, 'UF'), 'SP');
    await tap(tester, 'Usar este endereço');
    expect(sessionCount(tester), 6, reason: 'só entra depois de aceito');
    cameras.issue = null;
    ocr.fail = false;
    await tap(tester, 'Adicionar e ler próxima');
    await readAndNext(tester, 8);
    await tap(tester, 'Revisar lista');
    expect(draftLines(tester), [
      for (var n = 1; n <= 6; n++) line(n),
      'Logradouro: Rua Digitada | Número: 7 | Cidade: Cidade Teste | UF: SP',
      line(8),
    ]);
  });

  testWidgets('editar volta para a leitura; desistir da edição mantém o resultado', (tester) async {
    await pump(tester);
    await tap(tester, 'Ler etiqueta');
    await readAndNext(tester, 1);
    await read(tester, ['DESTINATARIO', 'Rua Teste', 'Cidade Teste - SP']);
    expect(await enabled(tester, 'Adicionar e ler próxima'), isFalse);
    await tap(tester, 'Editar');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Falta completar o endereço. Toque em Editar.'), findsOneWidget);
    await tap(tester, 'Editar');
    await tester.enterText(find.byType(TextField).at(1), '2');
    await tap(tester, 'Usar este endereço');
    await tap(tester, 'Adicionar à lista');
    expect(draftLines(tester), [line(1), 'Logradouro: Rua Teste | Número: 2 | Cidade: Cidade Teste | UF: SP']);
    expect(cameras.closed, cameras.opened);
  });

  testWidgets('revisar com uma leitura na tela: avisa e não a inclui', (tester) async {
    await pump(tester);
    await tap(tester, 'Ler etiqueta');
    await readAndNext(tester, 1);
    await read(tester, label(2));
    await tap(tester, 'Revisar lista');
    expect(find.textContaining('ainda não foi adicionada'), findsOneWidget);
    await tap(tester, 'Revisar lista');
    expect(draftLines(tester), [line(1)]);
  });

  group('interrupções no meio da sequência', () {
    testWidgets('pausa durante a foto e volta rápida: câmera nova intacta, nada incluído', (tester) async {
      await pump(tester);
      await tap(tester, 'Ler etiqueta');
      await readAndNext(tester, 1);
      ocr.lines = label(2);
      cameras.captureGate = Completer<void>();
      await tester.tap(find.text('Ler'));
      await tester.pump();
      lifecycle(tester, away);
      lifecycle(tester, back);
      await tester.pumpAndSettle();
      final closed = cameras.closed;
      cameras.captureGate!.complete();
      await tester.idle();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(cameras.closed, closed, reason: 'a foto atrasada não fecha a câmera nova');
      expect(cameras.maxLive, 1);
      expect(sessionCount(tester), 1);
      expect(ocr.seen, hasLength(1));
      expect(File(cameras.captures.last).existsSync(), isFalse);
      cameras.captureGate = null;
      await readAndNext(tester, 2);
      expect(sessionCount(tester), 2);
    });

    testWidgets('sair durante o OCR e revisar: a leitura atrasada não entra', (tester) async {
      await pump(tester);
      await tap(tester, 'Ler etiqueta');
      await readAndNext(tester, 1);
      ocr
        ..lines = label(2)
        ..gate = Completer<void>();
      await tester.tap(find.text('Ler'));
      await tester.pump();
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('ainda não foi adicionada'), findsOneWidget);
      await tester.tap(find.text('Revisar lista').last);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      ocr.gate!.complete();
      await tester.pumpAndSettle();
      expect(draftLines(tester), [line(1)]);
      expect(File(cameras.captures.last).existsSync(), isFalse);
      expect(cameras.closed, cameras.opened);
    });

    for (final during in ['OCR', 'edição', 'pergunta ao sair']) {
      testWidgets('troca de conta durante $during: nada passa para a outra conta', (tester) async {
        final server = await pump(tester, draft: 'Rua Antiga, 1');
        await tap(tester, 'Ler etiqueta');
        await readAndNext(tester, 1);
        if (during == 'OCR') {
          ocr
            ..lines = label(2)
            ..gate = Completer<void>();
          await tester.tap(find.text('Ler'));
          await tester.pump();
          await tester.pump();
        } else if (during == 'edição') {
          await read(tester, label(2));
          await tap(tester, 'Editar');
        } else {
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
        }
        await store.start(const SessionTokens(accessToken: 'b', refreshToken: 'rb'));
        await tester.pump();
        ocr.gate?.complete();
        await tester.pumpAndSettle();
        expect(find.textContaining('Rua Teste'), findsNothing);
        expect(find.text('Hoje').evaluate(), isNotEmpty);
        expect(sessionCount(tester), 0);
        expect(scope(tester).read(addressEntryProvider).hasDraft, isFalse);
        expect(cameras.closed, cameras.opened);
        expect(imports(server), isEmpty);
        expect(cameras.captures.every((p) => !File(p).existsSync()), isTrue);
      });
    }
  });

  testWidgets('sem rede: lê e guarda; ao verificar depois, um POST com o que foi aprovado', (tester) async {
    var offline = true;
    backend.override = (r) async =>
        offline ? throw DioException(requestOptions: r, type: DioExceptionType.connectionError) : null;
    final server = await pump(tester);
    ProviderScope.containerOf(tester.element(find.byType(Scaffold).first))
        .read(addressEntryProvider.notifier)
        .setText('Rua Antiga, 1');
    await tester.pumpAndSettle();
    await tap(tester, 'Endereços em conferência');
    await tap(tester, 'Ler etiqueta');
    await readAndNext(tester, 1);
    await read(tester, label(2));
    await tap(tester, 'Adicionar à lista');
    await tap(tester, 'Verificar endereços');
    expect(draftLines(tester), ['Rua Antiga, 1', line(1), line(2)], reason: 'a falha não perde nada');
    expect(backend.batches, isEmpty);
    offline = false;
    final before = imports(server).length;
    await tap(tester, 'Verificar endereços');
    expect(imports(server).skip(before).where((r) => r.method == 'POST'), hasLength(1));
    expect(backend.batches, hasLength(1));
  });

  testWidgets('limite do plano: bloqueia endereço novo com explicação e preserva a sessão', (tester) async {
    maxStops = 2;
    await pump(tester);
    await tap(tester, 'Ler etiqueta');
    await readAndNext(tester, 1);
    await readAndNext(tester, 2);
    await read(tester, label(3));
    expect(find.textContaining('Seu plano permite até 2 paradas'), findsOneWidget);
    expect(await enabled(tester, 'Adicionar e ler próxima'), isFalse);
    expect(sessionCount(tester), 2);
  });

  testWidgets('limite de uma parada, "R. Exemplo" e "Rua Exemplo": exige a escolha, avisa e mantém as duas', (
    tester,
  ) async {
    maxStops = 1;
    final server = await pump(tester);
    List<String> at(String street) => [
      'DESTINATARIO', '$street, 45', 'Complemento: apto 8', 'Bairro: Centro', 'Cidade Teste - SP', '01310-100', //
    ];
    await tap(tester, 'Ler etiqueta');
    await read(tester, at('R. Exemplo'));
    await tap(tester, 'Adicionar e ler próxima');
    await read(tester, at('Rua Exemplo'));
    expect(find.textContaining('Seu plano permite até'), findsNothing);
    expect(await enabled(tester, 'Adicionar e ler próxima'), isFalse);
    await tap(tester, 'É outra encomenda');
    await reveal(tester, 'Adicionar à lista');
    expect(find.textContaining('pode passar de 1 parada'), findsOneWidget);
    await tap(tester, 'Adicionar à lista');
    expect(draftLines(tester), hasLength(2));
    await tap(tester, 'Verificar endereços');
    expect(imports(server).where((r) => r.method == 'POST'), hasLength(1));
  });

  testWidgets('correção pendente: a câmera não abre e lote, correção e rota escolhida ficam como estão', (
    tester,
  ) async {
    await pump(tester, draft: 'Rua Antiga, 1\nRua Antiga, 2');
    final entry = scope(tester).read(addressEntryProvider.notifier);
    entry.chooseExisting('route-x');
    await settle(tester, entry.submit());
    backend.override = (r) async =>
        r.method == 'PUT' ? throw DioException(requestOptions: r, type: DioExceptionType.receiveTimeout) : null;
    await settle(tester, entry.correctLine(1, 'Rua Corrigida, 1'));
    final before = scope(tester).read(addressEntryProvider);
    expect(before.pendingCorrection, isNotNull);
    await tap(tester, 'Ler etiqueta');
    expect(cameras.opened, 0);
    expect(find.text('Há uma pendência na conferência. Resolva antes de ler novas etiquetas.'), findsOneWidget);
    final after = scope(tester).read(addressEntryProvider);
    expect(after.batch?.id, before.batch?.id);
    expect(after.pendingCorrection, same(before.pendingCorrection));
    expect(after.target, before.target);
    expect(entry.appendScanned([line(1)]), isFalse);
  });

  testWidgets('confirmação sem resposta: as leituras não mexem no lote até haver certeza', (tester) async {
    await pump(tester, draft: 'Rua Antiga, 1');
    final entry = scope(tester).read(addressEntryProvider.notifier);
    entry.chooseNew(DateTime(2026, 12, 17));
    await settle(tester, entry.submit());
    var down = false;
    backend.override = (r) async {
      down = down || r.path.endsWith('/commit');
      return down ? throw DioException(requestOptions: r, type: DioExceptionType.receiveTimeout) : null;
    };
    await settle(tester, entry.confirm(DateTime(2026, 12, 17)));
    expect(scope(tester).read(addressEntryProvider).acceptsScans, isFalse);
    expect(entry.appendScanned([line(1)]), isFalse);
    expect(scope(tester).read(addressEntryProvider).batch, isNotNull);
    backend.override = null;
    await settle(tester, entry.refresh());
    expect(scope(tester).read(addressEntryProvider).acceptsScans, isTrue, reason: 'o servidor disse que não entrou');
    await tester.pumpAndSettle();
  });

  testWidgets('lote já verificado: a inclusão exige nova verificação e preserva a rota escolhida', (tester) async {
    await pump(tester, draft: 'Rua Antiga, 1');
    final entry = scope(tester).read(addressEntryProvider.notifier);
    entry.chooseExisting('route-x');
    await settle(tester, entry.submit());
    expect(scope(tester).read(addressEntryProvider).phase, EntryPhase.reviewed);
    expect(entry.appendScanned([line(1)]), isTrue);
    final state = scope(tester).read(addressEntryProvider);
    expect((state.phase, state.batch), (EntryPhase.editing, null));
    expect(state.target, const ExistingRouteTarget('route-x'));
    await tester.pumpAndSettle();
  });

  for (final count in [10, 20, 50]) {
    testWidgets('sessão de $count etiquetas: ordem, total e uma operação por vez', (tester) async {
      final server = await pump(tester);
      await tap(tester, 'Ler etiqueta');
      for (var n = 1; n <= count; n++) {
        await readAndNext(tester, n);
      }
      expect(find.text('$count encomendas na lista'), findsOneWidget);
      expect((cameras.maxLive, ocr.maxRunning), (1, 1));
      expect(ocr.seen, hasLength(count));
      await tap(tester, 'Revisar lista');
      expect(draftLines(tester), [for (var n = 1; n <= count; n++) line(n)]);
      expect(imports(server), isEmpty);
      expect(cameras.closed, cameras.opened);
      expect(dir.listSync(), isEmpty, reason: 'nenhuma foto fica');
    });
  }

  for (final width in [320.0, 430.0]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('$width pt, texto ${scale}x, movimento reduzido: sem corte, alvos e rótulos', (tester) async {
        tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
          disableAnimations: true,
        );
        final semantics = tester.ensureSemantics();
        await pump(tester, size: Size(width, width == 320 ? 568 : 932), textScale: scale);
        Future<void> check(String where) async {
          expect(tester.takeException(), isNull, reason: where);
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline), reason: where);
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline), reason: where);
        }

        await tap(tester, 'Ler etiqueta');
        await check('câmera');
        await readAndNext(tester, 10);
        await check('câmera com a sessão');
        final total = find.ancestor(
          of: find.text('1 encomenda na lista'),
          matching: find.byWidgetPredicate((w) => w is Semantics && w.properties.liveRegion == true),
        );
        expect(total, findsWidgets, reason: 'o total é anunciado sem mover o foco');
        await read(tester, label(10));
        await check('resultado');
        await reveal(tester, 'Adicionar à lista');
        await check('resultado, botões');
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await check('sair');
        semantics.dispose();
      });
    }
  }
}
