import 'dart:async';
import 'dart:convert';

import 'package:delivery_intelligence/core/api/api_providers.dart';
import 'package:delivery_intelligence/core/config/app_config.dart';
import 'package:delivery_intelligence/features/address_entry/data/map_source.dart';
import 'package:delivery_intelligence/features/address_entry/domain/delivery_point.dart';
import 'package:delivery_intelligence/features/address_entry/presentation/map_surface.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/app_harness.dart';
import '../../support/design_harness.dart';
import '../../support/fake_adapter.dart';

/// CTO REVIEW 014-B.2: provedor e estados do mapa, sem internet e sem chave. O mapa nativo é substituído por um dublê.
final _style = MapStyle(
  json: '{}',
  layers: const ['ruas'],
  headers: const {},
  origin: Uri.parse('https://tiles.stadiamaps.com'),
);

class _Source implements MapSource {
  final loads = <({bool dark, DeliveryPoint around, Completer<MapStyle> answer})>[];

  @override
  Future<MapStyle> load({required bool dark, required DeliveryPoint around}) {
    final answer = Completer<MapStyle>();
    loads.add((dark: dark, around: around, answer: answer));
    return answer.future;
  }
}

void main() {
  group('provedor', () {
    const json = '{"layers":[{"id":"fundo","type":"background"},{"id":"ruas","source":"m"}]}';
    final around = DeliveryPoint.tryFrom(-23.561414, -46.655888)!;
    late FakeAdapter server;

    StadiaMapSource source(Future<ResponseBody> Function(RequestOptions r) handler) => StadiaMapSource(
      key: 'chave-de-teste',
      base: Uri.parse('https://tiles.stadiamaps.com'),
      adapter: server = FakeAdapter(handler),
    );
    // Como a Stadia: o cliente HTTP trata JSON declarado de outro jeito.
    ResponseBody style([String body = json]) => ResponseBody.fromString(
      body,
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
    bool isTile(RequestOptions r) => r.uri.path.endsWith('.pbf');

    test('chave só no cabeçalho; nada de endereço, lote ou sessão; camadas com dados', () async {
      final loaded = await source((_) async => style()).load(dark: false, around: around);
      expect(loaded.layers, ['ruas']);
      expect(loaded.json, json, reason: 'o texto do provedor, sem conversão');
      expect(loaded.headers, {'Authorization': 'Stadia-Auth chave-de-teste'});
      expect(loaded.json, isNot(contains('chave')));
      expect('$loaded', isNot(contains('chave')));
      expect(server.requests.map((r) => r.uri.toString()), [
        'https://tiles.stadiamaps.com/styles/alidade_smooth.json',
        'https://tiles.stadiamaps.com/data/openmaptiles/14/6068/9295.pbf',
      ]);
      for (final request in server.requests) {
        expect(request.headers['Authorization'], 'Stadia-Auth chave-de-teste');
        expect(request.data, isNull);
      }
    });

    test('tema escuro usa o estilo escuro', () async {
      await source((_) async => style()).load(dark: true, around: around);
      expect(server.requests.first.uri.path, '/styles/alidade_smooth_dark.json');
    });

    test('estilo entregue e bloco recusado (chave ou cota): indisponível, não um mapa vazio', () async {
      for (final status in [401, 403, 429, 500]) {
        await expectLater(
          source((r) async => isTile(r) ? ResponseBody.fromString('', status) : style())
              .load(dark: false, around: around),
          throwsA(MapFailure.unavailable),
        );
      }
    });

    test('sem rede: offline; estilo ilegível ou sem camadas: indisponível', () async {
      await expectLater(
        source((r) async => throw DioException.connectionError(requestOptions: r, reason: 'x'))
            .load(dark: false, around: around),
        throwsA(MapFailure.offline),
      );
      for (final body in ['não é json', '{}', '[]', '{"layers":[{"id":"fundo"}]}']) {
        await expectLater(
          source((_) async => style(body)).load(dark: false, around: around),
          throwsA(MapFailure.unavailable),
        );
      }
    });

    test('sem chave não há mapa', () {
      ProviderContainer container(AppConfig config) {
        final c = ProviderContainer(overrides: [appConfigProvider.overrideWithValue(config)]);
        addTearDown(c.dispose);
        return c;
      }

      expect(container(devConfig).read(mapSurfaceProvider), isNull);
      final withKey = AppConfig(environment: AppEnvironment.dev, apiBaseUrl: devConfig.apiBaseUrl, mapApiKey: 'k');
      expect(container(withKey).read(mapSurfaceProvider), isNotNull);
      expect(jsonEncode('${container(withKey).read(mapSourceProvider)}'), isNot(contains('Stadia-Auth')));
    });
  });

  group('estados', () {
    late _Source source;
    late List<NativeMapSpec> specs;
    late List<(double, double)> picks;
    late int lost;

    setUp(() {
      source = _Source();
      specs = [];
      picks = [];
      lost = 0;
    });

    Future<void> pump(WidgetTester tester, {Brightness brightness = Brightness.light, DeliveryPoint? center}) =>
        pumpDesign(
          tester,
          ProviderScope(
            overrides: [
              nativeMapProvider.overrideWithValue((spec) {
                specs.add(spec);
                return const Text('mapa nativo');
              }),
            ],
            child: MapSurface(
              source: source,
              center: center,
              onPicked: (lat, lng) => picks.add((lat, lng)),
              onLost: () => lost++,
            ),
          ),
          brightness: brightness,
          scroll: false,
        );

    Future<void> ready(WidgetTester tester) async {
      source.loads.last.answer.complete(_style);
      await tester.pump();
      specs.last.onReady();
      await tester.pump();
    }

    final loading = find.text('Carregando o mapa…');

    testWidgets('só aceita toque depois de haver mapa desenhado; crédito à vista', (tester) async {
      await pump(tester);
      expect(loading, findsOneWidget);
      expect(source.loads.single.around, servedArea, reason: 'sem referência, a área atendida');
      source.loads.single.answer.complete(_style);
      await tester.pump();
      expect(loading, findsOneWidget, reason: 'estilo carregado ainda não é mapa');
      specs.last.onTap(const PointTap(-23.5, -46.6));
      expect(picks, isEmpty);
      specs.last.onReady();
      await tester.pump();
      expect(loading, findsNothing);
      expect(find.text('© Stadia Maps © OpenMapTiles © OpenStreetMap'), findsOneWidget);
      expect(picks, isEmpty, reason: 'abrir não escolhe');
      specs.last.onTap(const PointTap(-23.5, -46.6));
      expect(picks, [(-23.5, -46.6)]);
      expect(lost, 0);
    });

    testWidgets('longe demais ou sem mapa no lugar: explica, não escolhe e o mapa continua', (tester) async {
      await pump(tester);
      await ready(tester);
      for (final (tap, message) in [
        (const TooFarTap(), 'Aproxime o mapa'),
        (const BlankTap(), 'O mapa não carregou neste lugar'),
      ]) {
        specs.last.onTap(tap);
        await tester.pump();
        expect(find.textContaining(message), findsOneWidget);
        expect(find.text('mapa nativo'), findsOneWidget);
      }
      expect(picks, isEmpty);
      expect(lost, 2, reason: 'a escolha anterior não pode ser confirmada no lugar da que foi recusada');
      specs.last.onTap(const PointTap(-23.5, -46.6));
      await tester.pump();
      expect(find.textContaining('não carregou neste lugar'), findsNothing);
      expect(picks, hasLength(1));
    });

    testWidgets('falha, nova tentativa e resposta atrasada do mapa antigo', (tester) async {
      await pump(tester);
      source.loads.single.answer.completeError(MapFailure.offline);
      await tester.pump();
      expect(find.textContaining('Confira a internet e tente de novo'), findsOneWidget);
      await tester.tap(find.text('Tentar de novo'));
      await tester.pump();
      expect(source.loads, hasLength(2));
      source.loads.last.answer.complete(_style);
      await tester.pump();
      final old = specs.last;
      await tester.pump(MapSurface.drawTimeout);
      expect(find.text('O mapa não abriu'), findsOneWidget, reason: 'nunca desenhou');
      old.onReady();
      old.onTap(const PointTap(-23.5, -46.6));
      await tester.pump();
      expect(find.text('O mapa não abriu'), findsOneWidget);
      expect(picks, isEmpty);
      expect(lost, 0);
      await tester.tap(find.text('Tentar de novo'));
      await tester.pump();
      await ready(tester);
      old.onTap(const PointTap(-23.5, -46.6));
      expect(picks, isEmpty);
      specs.last.onTap(const PointTap(-23.6, -46.7));
      expect(picks, [(-23.6, -46.7)]);
    });

    testWidgets('provedor recusou: diz que o serviço falhou, não a internet', (tester) async {
      await pump(tester);
      source.loads.single.answer.completeError(MapFailure.unavailable);
      await tester.pump();
      expect(find.textContaining('O serviço de mapas não respondeu como esperado'), findsOneWidget);
    });

    testWidgets('mapa nativo refeito: a escolha se perde até desenhar de novo', (tester) async {
      await pump(tester);
      await ready(tester);
      specs.last.onReset();
      await tester.pump();
      expect(lost, 1);
      expect(loading, findsOneWidget);
      specs.last.onTap(const PointTap(-23.5, -46.6));
      expect(picks, isEmpty);
      specs.last.onReady();
      await tester.pump();
      specs.last.onTap(const PointTap(-23.5, -46.6));
      expect(picks, hasLength(1));
    });

    testWidgets('troca de tema: carrega o outro estilo, perde a escolha e ignora o mapa antigo', (tester) async {
      await pump(tester);
      await ready(tester);
      final old = specs.last;
      await pump(tester, brightness: Brightness.dark);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(source.loads.last.dark, isTrue);
      expect(lost, 1);
      old.onTap(const PointTap(-23.5, -46.6));
      expect(picks, isEmpty);
    });

    testWidgets('fechar com o mapa carregando não deixa pendência', (tester) async {
      await pump(tester);
      await tester.pumpWidget(const SizedBox());
      source.loads.single.answer.complete(_style);
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });
}
