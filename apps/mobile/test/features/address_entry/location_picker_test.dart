import 'dart:async';
import 'dart:convert';

import 'package:delivery_intelligence/app/router.dart';
import 'package:delivery_intelligence/app/routes.dart';
import 'package:delivery_intelligence/core/api/api_providers.dart';
import 'package:delivery_intelligence/core/api/generated/delivery_api.dart' hide GeoPoint;
import 'package:delivery_intelligence/core/session/token_store.dart';
import 'package:delivery_intelligence/features/address_entry/application/address_entry_controller.dart';
import 'package:delivery_intelligence/features/address_entry/data/map_source.dart';
import 'package:delivery_intelligence/features/address_entry/domain/delivery_point.dart';
import 'package:delivery_intelligence/features/address_entry/domain/stop_review.dart';
import 'package:delivery_intelligence/features/address_entry/presentation/line_review_sheet.dart';
import 'package:delivery_intelligence/features/address_entry/presentation/location_picker_screen.dart';
import 'package:delivery_intelligence/features/address_entry/presentation/map_surface.dart';
import 'package:delivery_intelligence/features/routes/application/home_providers.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/app_harness.dart';
import '../../support/fake_adapter.dart';
import '../../support/fake_delivery_backend.dart';
import '../../support/fake_map_sdk.dart';

/// CTO REVIEW 014-B.1: ajuste manual do ponto, com um seletor de teste no lugar do mapa. Servidor simulado, dados
/// sintéticos.
void main() {
  late FakeDeliveryBackend backend;
  late FakeAdapter server;
  late List<DeliveryPoint?> centers;

  /// O que a próxima marcação no seletor de teste indica.
  late (double, double) next;

  /// O mapa de teste some.
  late VoidCallback loseMap;

  setUp(() {
    backend = FakeDeliveryBackend();
    centers = [];
    next = (-23.56141419, -46.65588819);
  });

  Widget surface(
    BuildContext context, {
    required DeliveryPoint? center,
    required void Function(double lat, double lng) onPicked,
    required VoidCallback onLost,
  }) {
    centers.add(center);
    loseMap = onLost;
    return Center(
      child: TextButton(onPressed: () => onPicked(next.$1, next.$2), child: const Text('marcar')),
    );
  }

  ProviderContainer container(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
  AddressEntryController entry(WidgetTester tester) => container(tester).read(addressEntryProvider.notifier);
  AddressEntryState state(WidgetTester tester) => container(tester).read(addressEntryProvider);
  LineResponse line(WidgetTester tester, int no) => lineOf(state(tester).batch, no)!;
  Iterable<RequestOptions> puts() => server.requests.where((r) => r.method == 'PUT');
  Iterable<RequestOptions> gets() =>
      server.requests.where((r) => r.method == 'GET' && r.path == '/api/v1/imports/batch-1');
  Map<String, Object?> body(RequestOptions r) =>
      (r.data is String ? jsonDecode(r.data as String) : r.data) as Map<String, Object?>;
  DioException lost(RequestOptions r) => DioException(requestOptions: r, type: DioExceptionType.receiveTimeout);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    await tester.pumpAndSettle();
  }

  Future<void> run(WidgetTester tester, Future<void> action) async {
    unawaited(action);
    await settle(tester);
  }

  Future<void> review(
    WidgetTester tester, {
    String text = 'Rua A, 1\nRua B, 2',
    bool withMap = true,
    MapSource? native,
    Size size = const Size(390, 844),
    double textScale = 1,
    Brightness brightness = Brightness.light,
  }) async {
    server = await pumpApp(
      tester,
      store: InMemoryTokenStore(testTokens),
      size: size,
      textScale: textScale,
      brightness: brightness,
      overrides: [
        clockProvider.overrideWithValue(() => DateTime(2026, 12, 26, 10)),
        if (native != null)
          mapSourceProvider.overrideWithValue(native)
        else if (withMap)
          mapSurfaceProvider.overrideWithValue(surface),
        if (brightness == Brightness.dark) followSystemTheme,
      ],
      server: backend.handle,
    );
    entry(tester).setText(text);
    await run(tester, entry(tester).submit());
    unawaited(container(tester).read(routerProvider).push(AppRoutes.entryReview));
    await tester.pumpAndSettle();
  }

  Future<void> tapOn(WidgetTester tester, Finder finder) async {
    if (finder.evaluate().isEmpty) {
      await tester.scrollUntilVisible(finder, 200, scrollable: find.byType(Scrollable).last);
    }
    await tester.ensureVisible(finder.first);
    await tester.pumpAndSettle();
    await tester.tap(finder.first);
    await settle(tester);
  }

  Future<void> openPicker(WidgetTester tester, String address) async {
    await tapOn(tester, find.text(address));
    await tapOn(tester, find.text('Ajustar no mapa'));
    expect(find.byType(LocationPickerScreen), findsOneWidget);
  }

  Future<void> place(WidgetTester tester, String address) async {
    await openPicker(tester, address);
    await tapOn(tester, find.text('marcar'));
    await tapOn(tester, find.text('Usar este ponto'));
  }

  Future<ResponseBody> otherDevice(int lineNo, double lat, double lng) => backend.handleDefault(
    RequestOptions(
      path: '/api/v1/imports/batch-1/lines/$lineNo/location',
      method: 'PUT',
      data: {'lat': lat, 'lng': lng},
    ),
  );

  group('ponto', () {
    test('seis casas, coordenadas negativas, latitude e longitude trocadas, ponto vizinho', () {
      final point = DeliveryPoint.tryFrom(-23.56141419, -46.65588851)!;
      expect((point.lat, point.lng), (-23.561414, -46.655889));
      expect(DeliveryPoint.tryFrom(point.lat, point.lng), point, reason: 'arredondar de novo não muda');
      expect(DeliveryPoint.tryFrom(-46.65588851, -23.56141419), isNot(point));
      expect(DeliveryPoint.tryFrom(-23.561415, -46.655889), isNot(point));
      expect('$point', isNot(contains('23')));
      for (final (lat, lng) in [(double.nan, 0.0), (0.0, double.infinity), (90.1, 0.0), (0.0, -180.1)]) {
        expect(DeliveryPoint.tryFrom(lat, lng), isNull);
      }
    });

    test('só está em vigor na linha certa, com origem manual e o mesmo ponto', () {
      LineResponse at(String status, String source, double lat, double lng, {String resolution = 'PENDING'}) =>
          LineResponse.fromJson({
            'lineNo': 2,
            'resolution': resolution,
            'geo': {
              'status': status,
              'location': {'lat': lat, 'lng': lng, 'source': source},
            },
          });
      final decision = PlacePoint(2, DeliveryPoint.tryFrom(-23.5614141, -46.6558881)!);
      expect(decision.appliedTo(at('MANUAL', 'MANUAL', -23.561414, -46.655888)), isTrue);
      expect(decision.appliedTo(at('LOCATED', 'CANDIDATE', -23.561414, -46.655888)), isFalse);
      expect(decision.appliedTo(at('MANUAL', 'CANDIDATE', -23.561414, -46.655888)), isFalse);
      expect(decision.appliedTo(at('LOCATED', 'MANUAL', -23.561414, -46.655888)), isFalse);
      expect(decision.appliedTo(at('MANUAL', 'MANUAL', -46.655888, -23.561414)), isFalse);
      expect(decision.appliedTo(at('MANUAL', 'MANUAL', -23.561415, -46.655888)), isFalse);
      expect(decision.appliedTo(at('MANUAL', 'MANUAL', -23.561414, -46.655888, resolution: 'IGNORED')), isFalse);
      expect(decision.appliedTo(null), isFalse);
    });
  });

  testWidgets('duas entregas ativas no mesmo ponto manual: a decisão da segunda não reconhece a primeira', (
    tester,
  ) async {
    await review(tester);
    await place(tester, 'Rua A, 1');
    await place(tester, 'Rua B, 2');
    final (first, second) = (line(tester, 1), line(tester, 2));
    expect(first.geo!.location!.lat, second.geo!.location!.lat);
    expect(first.geo!.location!.lng, second.geo!.location!.lng);
    final decision = PlacePoint(2, DeliveryPoint.tryFrom(next.$1, next.$2)!);
    expect(decision.appliedTo(second), isTrue);
    expect(decision.appliedTo(first), isFalse);
  });

  testWidgets('sem mapa configurado, nenhuma ação aparece e a linha localizada abre a correção', (tester) async {
    backend.finalGeo = (no) => no == 1 ? 'NOT_FOUND' : 'LOCATED';
    await review(tester, withMap: false);
    await tapOn(tester, find.text('Rua A, 1'));
    expect(find.byType(LineReviewSheet), findsOneWidget);
    expect(find.text('Ajustar no mapa'), findsNothing);
    Navigator.of(tester.element(find.byType(LineReviewSheet))).pop();
    await tester.pumpAndSettle();
    await tapOn(tester, find.text('Rua B, 2'));
    expect(find.byType(LineReviewSheet), findsNothing);
  });

  testWidgets('ajustar a segunda linha: um pedido, versão conferida, primeira intacta, texto intacto', (tester) async {
    backend.finalGeo = (no) => no == 2 ? 'NOT_FOUND' : 'LOCATED';
    await review(tester);
    final (text, version, first) = (state(tester).text, state(tester).batch!.version, line(tester, 1));
    final before = gets().length;
    await openPicker(tester, 'Rua B, 2');
    expect(find.text('Rua B, 2'), findsWidgets, reason: 'endereço e número à vista');
    final bottom = tester.getBottomLeft(find.widgetWithText(TextButton, 'Cancelar')).dy;
    expect(844 - bottom, lessThan(24), reason: 'o mapa ocupa o espaço livre: nada sobra embaixo dos botões');
    FilledButton use() => tester.widget(find.widgetWithText(FilledButton, 'Usar este ponto'));
    expect(use().onPressed, isNull, reason: 'o centro do mapa não é uma escolha');
    await tapOn(tester, find.text('marcar'));
    expect(puts(), isEmpty, reason: 'marcar ainda não grava');
    await tapOn(tester, find.text('Usar este ponto'));

    expect(puts().single.path, '/api/v1/imports/batch-1/lines/2/location');
    expect(body(puts().single), {'lat': -23.561414, 'lng': -46.655888, 'remember': false, 'version': version});
    expect(gets().length, before + 1, reason: 'o estado vem da consulta ao lote');
    expect(line(tester, 2).geo!.status, GeoStatus.manual);
    expect(line(tester, 1).toJson(), first.toJson());
    expect(state(tester).text, text);
    expect(state(tester).confirmable, isTrue);
    expect(find.textContaining('Local ajustado por você'), findsOneWidget);
  });

  testWidgets('linha localizada: o mapa abre no local atual; cancelar e voltar não gravam nada', (tester) async {
    await review(tester);
    await place(tester, 'Rua B, 2');
    final batch = state(tester).batch;
    for (final leave in [find.text('Cancelar'), find.byType(BackButton)]) {
      await openPicker(tester, 'Rua B, 2');
      expect(centers.last, DeliveryPoint.tryFrom(-23.561414, -46.655888));
      await tapOn(tester, find.text('marcar'));
      await tapOn(tester, leave);
      expect(find.byType(LocationPickerScreen), findsNothing);
      expect(state(tester).batch, same(batch));
    }
    expect(puts(), hasLength(1), reason: 'só o primeiro ajuste, o confirmado');
    // A correção pelo texto continua disponível.
    await tapOn(tester, find.text('Rua B, 2'));
    expect(find.text('Corrigir endereço'), findsOneWidget);
  });

  testWidgets('selecionar, perder o mapa e recuperar: só uma nova escolha habilita o envio', (tester) async {
    await review(tester);
    await openPicker(tester, 'Rua B, 2');
    FilledButton use() => tester.widget(find.widgetWithText(FilledButton, 'Usar este ponto'));
    await tapOn(tester, find.text('marcar'));
    expect(use().onPressed, isNotNull);
    loseMap();
    await settle(tester);
    expect(use().onPressed, isNull);
    expect(find.textContaining('Toque no lugar da entrega'), findsOneWidget);
    expect(puts(), isEmpty);
    next = (-23.6, -46.7);
    await tapOn(tester, find.text('marcar'));
    await tapOn(tester, find.text('Usar este ponto'));
    expect(body(puts().single), containsPair('lat', -23.6));
  });

  testWidgets('coordenada inválida do mapa não vira escolha', (tester) async {
    await review(tester);
    await openPicker(tester, 'Rua A, 1');
    next = (double.nan, 0);
    await tapOn(tester, find.text('marcar'));
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Usar este ponto')).onPressed, isNull);
  });

  testWidgets('toque duplo em "Usar este ponto": uma gravação', (tester) async {
    await review(tester);
    await openPicker(tester, 'Rua A, 1');
    await tapOn(tester, find.text('marcar'));
    final use = find.text('Usar este ponto');
    await tester.tap(use);
    await tester.tap(use, warnIfMissed: false);
    await settle(tester);
    expect(puts(), hasLength(1));
    expect(find.text('Rua A, 1'), findsOneWidget, reason: 'continua na conferência');
  });

  testWidgets('o mesmo pedido duas vezes seguidas: só o primeiro sai', (tester) async {
    await review(tester);
    final request = entry(tester).startPoint(1)!;
    final point = DeliveryPoint.tryFrom(-23.5, -46.6)!;
    unawaited(entry(tester).placePoint(request, point));
    await run(tester, entry(tester).placePoint(request, point));
    expect(puts(), hasLength(1));
  });

  testWidgets('a lista mudou com o mapa aberto e o app já sabe: nada é enviado', (tester) async {
    await review(tester);
    await openPicker(tester, 'Rua B, 2');
    await otherDevice(1, -23.7, -46.7);
    await run(tester, entry(tester).refresh());
    await tapOn(tester, find.text('marcar'));
    await tapOn(tester, find.text('Usar este ponto'));
    expect(puts(), isEmpty);
    expect(state(tester).decisionNotice, DecisionNotice.pointOutdated);
    expect(state(tester).reviewAgain, isTrue);
    expect(find.textContaining('A lista mudou enquanto você escolhia o ponto'), findsOneWidget);
  });

  testWidgets('a lista mudou e o app ainda não sabe: o servidor recusa e nada é reenviado', (tester) async {
    await review(tester);
    await openPicker(tester, 'Rua B, 2');
    await otherDevice(2, -23.7, -46.7);
    await tapOn(tester, find.text('marcar'));
    await tapOn(tester, find.text('Usar este ponto'));
    expect(puts(), hasLength(1));
    expect(state(tester).decisionNotice, DecisionNotice.notSaved);
    expect(line(tester, 2).geo!.location!.lat, -23.7, reason: 'vale o do servidor');
    expect(state(tester).confirmable, isFalse);
  });

  testWidgets('linha retirada, entrada bloqueada ou rascunho descartado: o ajuste não começa', (tester) async {
    await review(tester);
    final request = entry(tester).startPoint(2)!;
    await run(tester, entry(tester).correctLine(1, ''));
    expect(entry(tester).startPoint(1), isNull);
    expect(entry(tester).startPoint(99), isNull);
    entry(tester).discard();
    await settle(tester);
    final before = puts().length;
    await run(tester, entry(tester).placePoint(request, DeliveryPoint.tryFrom(-23.5, -46.6)!));
    expect(entry(tester).startPoint(2), isNull);
    expect(puts(), hasLength(before));
  });

  testWidgets('troca de conta com o mapa aberto: a tela sai e o ponto antigo é ignorado', (tester) async {
    await review(tester);
    await openPicker(tester, 'Rua A, 1');
    final c = container(tester);
    final notifier = c.read(addressEntryProvider.notifier);
    final request = notifier.startPoint(1)!;
    c.invalidate(sessionGenerationProvider);
    c.read(sessionGenerationProvider);
    c.invalidate(addressEntryProvider);
    expect(c.read(addressEntryProvider).batch, isNull);
    await settle(tester);
    expect(find.byType(LocationPickerScreen), findsNothing);
    await run(tester, c.read(addressEntryProvider.notifier).placePoint(request, DeliveryPoint.tryFrom(-23.5, -46.6)!));
    expect(puts(), isEmpty);
  });

  testWidgets('troca de conta com a gravação em andamento: a resposta tardia não volta', (tester) async {
    await review(tester);
    final hold = Completer<void>();
    backend.override = (r) async {
      if (r.method == 'PUT') {
        await hold.future;
      }
      return null;
    };
    final c = container(tester);
    final notifier = c.read(addressEntryProvider.notifier);
    unawaited(notifier.placePoint(notifier.startPoint(1)!, DeliveryPoint.tryFrom(-23.5, -46.6)!));
    await tester.pump();
    c.invalidate(sessionGenerationProvider);
    c.read(sessionGenerationProvider);
    c.invalidate(addressEntryProvider);
    c.read(addressEntryProvider);
    hold.complete();
    await settle(tester);
    expect(c.read(addressEntryProvider).hasDraft, isFalse);
    expect(c.read(addressEntryProvider).snapFlags, isEmpty);
  });

  for (final (status, code, message) in [
    (422, 'OUTSIDE_COVERAGE', 'fora da área atendida, e nada foi salvo'),
    (422, 'LOCATION_NOT_ROUTABLE', 'longe demais de uma rua'),
    (503, 'ROUTING_UNAVAILABLE', 'nada foi salvo'),
  ]) {
    testWidgets('$code: explica, mantém o local e deixa ajustar de novo', (tester) async {
      await review(tester);
      final before = line(tester, 1).toJson();
      backend.override = (r) async => r.method == 'PUT' ? problem(status, code) : null;
      await place(tester, 'Rua A, 1');
      expect(find.textContaining(message), findsOneWidget);
      expect(line(tester, 1).toJson(), before);
      expect(entry(tester).startPoint(1), isNotNull);
      expect(puts(), hasLength(1));
    });
  }

  group('aviso de distância', () {
    final notice = find.textContaining('um pouco longe da rua');

    testWidgets('fica no ponto que o causou e some quando ele muda', (tester) async {
      backend.locationWarnings = ['SNAP_FLAG'];
      await review(tester);
      await place(tester, 'Rua A, 1');
      expect(notice, findsOneWidget);
      next = (-23.561415, -46.655888);
      backend.locationWarnings = [];
      await place(tester, 'Rua A, 1');
      expect(line(tester, 1).geo!.location!.lat, -23.561415);
      expect(notice, findsNothing);
    });

    testWidgets('outro aparelho mudou o ponto: o aviso sai', (tester) async {
      backend.locationWarnings = ['SNAP_FLAG'];
      await review(tester);
      await place(tester, 'Rua A, 1');
      await otherDevice(1, -23.561415, -46.655888);
      await run(tester, entry(tester).refresh());
      expect(notice, findsNothing);
      expect(state(tester).reviewAgain, isTrue);
    });
  });

  group('resposta perdida', () {
    testWidgets('gravou: reconhece pelo lote, sem reenviar', (tester) async {
      await review(tester);
      backend.override = (r) async {
        if (r.method == 'PUT') {
          await backend.handleDefault(r);
          throw lost(r);
        }
        return null;
      };
      await place(tester, 'Rua B, 2');
      expect(state(tester).decisionNotice, DecisionNotice.pointRecovered);
      expect(find.text('Ponto recuperado. Confira o acesso pela rua.'), findsOneWidget);
      expect(find.textContaining('um pouco longe da rua'), findsNothing, reason: 'o aviso não é inventado');
      expect(line(tester, 2).geo!.status, GeoStatus.manual);
      expect(puts(), hasLength(1));
    });

    testWidgets('a consulta chega antes da gravação: não afirma que falhou, e o ponto aparece depois', (tester) async {
      await review(tester);
      late RequestOptions late;
      backend.override = (r) async {
        if (r.method == 'PUT') {
          late = r;
          throw lost(r);
        }
        return null;
      };
      await place(tester, 'Rua B, 2');
      expect(state(tester).decisionNotice, DecisionNotice.pointUnconfirmed);
      expect(find.textContaining('Não deu para saber se o ponto foi salvo'), findsOneWidget);
      expect(find.textContaining('não foi salva'), findsNothing);
      expect(state(tester).confirmable, isFalse, reason: 'exige nova conferência');
      await backend.handleDefault(late); // o pedido atrasado grava
      await run(tester, entry(tester).refresh());
      expect(line(tester, 2).geo!.status, GeoStatus.manual);
      expect(state(tester).reviewAgain, isTrue, reason: 'o local mudou: conferir de novo');
      expect(puts(), hasLength(1));
    });

    testWidgets('pedido atrasado grava antes do segundo ponto: a versão recusa o segundo', (tester) async {
      await review(tester);
      late RequestOptions late;
      backend.override = (r) async {
        if (r.method == 'PUT') {
          late = r;
          throw lost(r);
        }
        return null;
      };
      await place(tester, 'Rua B, 2');
      backend.override = null;
      await backend.handleDefault(late);
      next = (-23.6, -46.7);
      await place(tester, 'Rua B, 2');
      expect(line(tester, 2).geo!.location!.lat, -23.561414);
      expect(state(tester).decisionNotice, DecisionNotice.notSaved);
      expect(puts(), hasLength(2), reason: 'um por escolha');
    });

    testWidgets('gravou e a consulta falhou: bloqueia até conferir', (tester) async {
      await review(tester);
      backend.override = (r) async =>
          r.method == 'GET' && r.path.startsWith('/api/v1/imports/') ? problem(503, 'UNAVAILABLE') : null;
      await place(tester, 'Rua A, 1');
      expect(state(tester).sync, BatchSync.failed);
      expect(state(tester).confirmable, isFalse);
      expect(entry(tester).startPoint(1), isNull);
      backend.override = null;
      await run(tester, entry(tester).resyncBatch());
      expect(state(tester).decisionNotice, DecisionNotice.saved);
      expect(puts(), hasLength(1));
    });
  });

  testWidgets('candidatos e mapa convivem no mesmo painel', (tester) async {
    backend
      ..finalGeo = ((no) => no == 1 ? 'AMBIGUOUS' : 'LOCATED')
      ..candidates = {
        1: [
          {'rank': 0, 'lat': -23.5, 'lng': -46.6, 'matchedStreet': 'RUA A', 'matchedNumber': 1, 'provider': 'CNEFE'},
        ],
      };
    await review(tester);
    await tapOn(tester, find.text('Rua A, 1'));
    expect(find.text('Usar este local'), findsOneWidget);
    await tapOn(tester, find.text('Ajustar no mapa'));
    expect(centers.last, DeliveryPoint.tryFrom(-23.5, -46.6));
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Usar este ponto')).onPressed,
      isNull,
      reason: 'o centro só enquadra: não é uma escolha',
    );
    await tapOn(tester, find.text('marcar'));
    await tapOn(tester, find.text('Usar este ponto'));
    expect(body(puts().single).containsKey('candidateRank'), isFalse);
    expect(line(tester, 1).geo!.status, GeoStatus.manual);
  });

  for (final brightness in Brightness.values) {
    testWidgets('acessível: 320 pt, texto 200%, ${brightness.name}, movimento reduzido', (tester) async {
      final semantics = tester.ensureSemantics();
      tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
        disableAnimations: true,
      );
      const address = 'Rua Marechal de Nome Muito Comprido da Silva, 1234';
      await review(tester, text: address, size: const Size(320, 640), textScale: 2, brightness: brightness);
      Future<void> check() async {
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      }

      await tapOn(tester, find.text(address));
      await check();
      final adjust = find.text('Ajustar no mapa');
      await tester.ensureVisible(adjust);
      await tester.pumpAndSettle();
      await tester.tap(adjust);
      await tester.pump();
      await tester.pump();
      expect(find.byType(LocationPickerScreen), findsOneWidget, reason: 'sem animação de entrada');
      await check();
      await tester.tap(find.text('marcar'));
      await tester.pumpAndSettle();
      await check();
      expect(tester.getSize(find.byType(TextButton).first).height, greaterThanOrEqualTo(48));
      semantics.dispose();
    });
  }

  /// CTO REVIEW 014-B.2-R1, seção 2: adaptador e plugin de verdade, com o SDK simulado por baixo. Nada de esperas fixas:
  /// o teste decide quando cada chamada ao SDK responde.
  group('troca do pino no mapa nativo', () {
    const a = (-23.5611, -46.6551);
    const b = (-23.5622, -46.6562);
    const c = (-23.5633, -46.6573);
    late FakeMapSdk sdk;

    setUp(() => sdk = FakeMapSdk());

    FilledButton use(WidgetTester tester) => tester.widget(find.widgetWithText(FilledButton, 'Usar este ponto'));
    bool blocked(WidgetTester tester) => use(tester).onPressed == null;

    Future<void> frames(WidgetTester tester) async {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    /// O pino é desenhado pelo motor gráfico, fora do relógio do teste.
    Future<void> untilDrawn(WidgetTester tester) async {
      final loading = find.text('Carregando o mapa…');
      for (var i = 0; i < 400 && loading.evaluate().isNotEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
        await tester.pump();
      }
      expect(loading, findsNothing);
      await frames(tester);
    }

    Future<void> open(WidgetTester tester) async {
      await review(tester, native: const _NativeSource());
      await tapOn(tester, find.text('Rua B, 2'));
      await tester.tap(find.text('Ajustar no mapa'));
      await frames(tester);
      await untilDrawn(tester);
      sdk.view.zoomTo(17);
    }

    Future<void> pick(WidgetTester tester, (double, double) at) async {
      sdk.view.tap(at.$1, at.$2);
      await frames(tester);
    }

    Future<void> openWithA(WidgetTester tester) async {
      await open(tester);
      expect(blocked(tester), isTrue);
      await pick(tester, a);
      expect(blocked(tester), isFalse);
    }

    Future<void> confirm(WidgetTester tester) async {
      await tester.tap(find.text('Usar este ponto'), warnIfMissed: false);
      await frames(tester);
    }

    testWidgets('A escolhido, B em consulta: confirmar não grava; B concluído grava só B, uma vez', (tester) async {
      await openWithA(tester);
      final query = sdk.hold('queryTap');
      sdk.view.tap(b.$1, b.$2);
      await tester.pump();
      await confirm(tester);
      expect(puts(), isEmpty);
      expect(find.byType(LocationPickerScreen), findsOneWidget);
      expect(blocked(tester), isTrue);

      final mark = sdk.hold('mark');
      query.complete();
      await frames(tester);
      expect(blocked(tester), isTrue, reason: 'o pino de B ainda não foi aplicado');
      mark.complete();
      await frames(tester);
      expect(blocked(tester), isFalse);
      expect(sdk.view.markers.single.latitude, closeTo(b.$1, 1e-9));
      expect(sdk.view.markers.single.longitude, closeTo(b.$2, 1e-9));
      await confirm(tester);
      await settle(tester);
      expect(body(puts().single), allOf(containsPair('lat', b.$1), containsPair('lng', b.$2)));
    });

    testWidgets('B toca e a confirmação chega antes de a tela se redesenhar: nada é gravado', (tester) async {
      await openWithA(tester);
      sdk.hold('queryTap');
      final press = use(tester).onPressed!;
      sdk.view.tap(b.$1, b.$2);
      press();
      await frames(tester);
      expect(puts(), isEmpty);
      expect(find.byType(LocationPickerScreen), findsOneWidget);
    });

    for (final (name, method) in [('a consulta', 'queryTap'), ('a aplicação do pino', 'mark')]) {
      testWidgets('$name de B falha no SDK: bloqueado até nova escolha válida', (tester) async {
        await openWithA(tester);
        sdk.failing.add(method);
        await pick(tester, b);
        expect(blocked(tester), isTrue);
        await confirm(tester);
        expect(puts(), isEmpty);
        sdk.failing.clear();
        await pick(tester, c);
        expect(blocked(tester), isFalse);
        expect(sdk.view.markers, hasLength(1));
        await confirm(tester);
        await settle(tester);
        expect(body(puts().single), containsPair('lat', c.$1));
      });
    }

    testWidgets('B com coordenada inválida ou zoom insuficiente: bloqueado', (tester) async {
      await openWithA(tester);
      await pick(tester, (double.nan, b.$2));
      expect(blocked(tester), isTrue);
      await pick(tester, a);
      expect(blocked(tester), isFalse);
      sdk.view.zoomTo(10);
      await pick(tester, b);
      expect(blocked(tester), isTrue);
      expect(puts(), isEmpty);
    });

    testWidgets('o estilo volta na mesma instância durante a consulta: a resposta antiga não vale', (tester) async {
      await openWithA(tester);
      final query = sdk.hold('queryTap');
      sdk.view.tap(b.$1, b.$2);
      await tester.pump();
      sdk.view.styleLoaded();
      await frames(tester);
      await untilDrawn(tester);
      query.complete();
      await frames(tester);
      expect(blocked(tester), isTrue);
      await pick(tester, c);
      await confirm(tester);
      await settle(tester);
      expect(body(puts().single), containsPair('lat', c.$1));
    });

    testWidgets('o estilo volta com o pino de B sendo aplicado: B não vale', (tester) async {
      await openWithA(tester);
      final mark = sdk.hold('mark');
      sdk.view.tap(b.$1, b.$2);
      await frames(tester);
      sdk.view.styleLoaded();
      await frames(tester);
      await untilDrawn(tester);
      mark.complete();
      await frames(tester);
      expect(blocked(tester), isTrue);
      expect(puts(), isEmpty);
    });

    testWidgets('dois toques com respostas fora de ordem: vale o último, com um pino só', (tester) async {
      await openWithA(tester);
      final first = sdk.hold('queryTap');
      final second = sdk.hold('queryTap');
      sdk.view.tap(b.$1, b.$2);
      await tester.pump();
      sdk.view.tap(c.$1, c.$2);
      await tester.pump();
      second.complete();
      await frames(tester);
      first.complete();
      await frames(tester);
      expect(sdk.view.markers, hasLength(1));
      await confirm(tester);
      await settle(tester);
      expect(body(puts().single), containsPair('lat', c.$1));
    });

    testWidgets('o dedo no mapa já bloqueia, antes de o SDK avisar o toque; arrastar não muda a escolha', (
      tester,
    ) async {
      await openWithA(tester);
      final map = tester.getCenter(find.byType(MapSurface));
      await tester.dragFrom(map, const Offset(80, 60));
      await frames(tester);
      expect(blocked(tester), isFalse);
      expect(sdk.view.markers, hasLength(1));
      await tester.tapAt(map);
      await tester.pump();
      expect(blocked(tester), isTrue);
      await confirm(tester);
      expect(puts(), isEmpty);
      await frames(tester);
      expect(sdk.view.markers, isEmpty, reason: 'sem escolha, sem pino');
    });

    testWidgets('sair com a consulta em andamento não grava nem deixa erro', (tester) async {
      await openWithA(tester);
      final query = sdk.hold('queryTap');
      sdk.view.tap(b.$1, b.$2);
      await tester.pump();
      await tester.tap(find.text('Cancelar'));
      await settle(tester);
      query.complete();
      await settle(tester);
      expect(find.byType(LocationPickerScreen), findsNothing);
      expect(puts(), isEmpty);
      expect(tester.takeException(), isNull);
    });
  });
}

class _NativeSource implements MapSource {
  const _NativeSource();

  @override
  Future<MapStyle> load({required bool dark, required DeliveryPoint around}) async => MapStyle(
    json: '{"version":8,"sources":{},"layers":[]}',
    layers: const ['ruas'],
    headers: const {},
    origin: Uri.parse('https://tiles.stadiamaps.com'),
  );
}
