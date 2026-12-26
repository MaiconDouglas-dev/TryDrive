import 'dart:io';

import 'package:delivery_intelligence/features/address_entry/data/map_source.dart';
import 'package:delivery_intelligence/features/address_entry/presentation/map_surface.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/design_harness.dart';
import '../../support/fake_adapter.dart';
import '../../support/fake_map_sdk.dart';

/// CTO REVIEW 014-B.2-R1, seção 1: a chave do mapa só acompanha pedidos à origem do provedor. Chave fictícia.
void main() {
  const provider = 'https://tiles.stadiamaps.com';
  const style =
      '{"version":8,"layers":[{"id":"ruas","type":"line","source":"m"}],"sources":{'
      '"m":{"type":"vector","tiles":["$provider/data/{z}/{x}/{y}.pbf"]},'
      '"fora":{"type":"vector","tiles":["https://outra-origem.test/{z}/{x}/{y}.pbf"]}}}';

  StadiaMapSource source() => StadiaMapSource(
    key: 'chave-de-teste',
    base: Uri.parse(provider),
    adapter: FakeAdapter(
      (_) async => ResponseBody.fromString(
        style,
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      ),
    ),
  );

  group('mapa nativo', () {
    late FakeMapSdk sdk;
    setUp(() => sdk = FakeMapSdk());

    Future<void> frames(WidgetTester tester) async {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    /// Mapas abertos ao mesmo tempo, pelo nome: na troca de tela, o antigo sai depois de o novo entrar.
    Future<void> show(WidgetTester tester, List<String> maps) async {
      await pumpDesign(
        tester,
        ProviderScope(
          child: Column(
            children: [
              for (final name in maps)
                Expanded(
                  key: ValueKey(name),
                  child: MapSurface(
                    source: _sources[name] ??= source(),
                    center: null,
                    onPicked: (_, _) {},
                    onLost: () {},
                  ),
                ),
            ],
          ),
        ),
        scroll: false,
      );
      await frames(tester);
    }

    bool? sent(String host) => sdk.requests.where((r) => r.url.contains(host)).map((r) => r.key).toSet().singleOrNull;

    testWidgets('primeira carga: o provedor recebe a chave; outra origem, não; nunca há chave sem filtro', (
      tester,
    ) async {
      await show(tester, ['a']);
      expect(sent('tiles.stadiamaps.com'), isTrue);
      expect(sent('outra-origem.test'), isFalse);
      expect(sdk.calls, isNot(contains('setHttpHeaders')));
      expect(sdk.keySentTo('$provider/fonts/x.pbf'), isTrue);
      for (final url in [
        'http://tiles.stadiamaps.com/a',
        '$provider.outra.test/a',
        '$provider:8443/a',
        '$provider@outra.test/a',
        'https://outra.test/?u=$provider/a',
        'https://outra.test/$provider/a',
        'https://tilesXstadiamaps.com/a',
        'https://api.stadiamaps.com/a',
      ]) {
        expect(sdk.keySentTo(url), isFalse, reason: url);
      }
    });

    testWidgets('nenhum recurso remoto é pedido antes de o SDK confirmar o filtro', (tester) async {
      final gate = sdk.hold('setCustomHeaders');
      await show(tester, ['a']);
      expect(sdk.requests, isEmpty);
      gate.complete();
      await frames(tester);
      expect(sent('tiles.stadiamaps.com'), isTrue);
    });

    testWidgets('o SDK recusou o filtro: o estilo não carrega e a falha aparece', (tester) async {
      sdk.failing.add('setCustomHeaders');
      await show(tester, ['a']);
      expect(sdk.requests, isEmpty);
      expect(find.text('O mapa não abriu'), findsOneWidget);
    });

    testWidgets('sair apaga a chave do SDK; reabrir a devolve', (tester) async {
      await show(tester, ['a']);
      await show(tester, []);
      expect(sdk.keySentTo('$provider/a'), isFalse);
      await show(tester, ['b']);
      expect(sdk.keySentTo('$provider/a'), isTrue);
    });

    testWidgets('o mapa antigo sai depois de o novo abrir: a chave do novo continua, e sai com ele', (tester) async {
      await show(tester, ['a']);
      await show(tester, ['a', 'b']);
      await show(tester, ['b']);
      expect(sdk.keySentTo('$provider/a'), isTrue);
      await show(tester, []);
      expect(sdk.keySentTo('$provider/a'), isFalse);
    });

    testWidgets('sair com o filtro ainda em andamento não deixa chave nem carrega o estilo', (tester) async {
      final gate = sdk.hold('setCustomHeaders');
      await show(tester, ['a']);
      await show(tester, []);
      gate.complete();
      await frames(tester);
      expect(sdk.requests, isEmpty);
      expect(sdk.keySentTo('$provider/a'), isFalse);
      expect(tester.takeException(), isNull);
    });
  });

  test('cliente HTTP: redirecionamento não é seguido, e o destino nada recebe', () async {
    await HttpOverrides.runWithHttpOverrides(() async {
      final (provider, other) = (await _Local.start(), await _Local.start());
      addTearDown(provider.server.close);
      addTearDown(other.server.close);
      for (final target in [other.uri, other.uri.replace(host: 'localhost'), provider.uri]) {
        provider.redirectTo = target.resolve('/destino');
        await expectLater(
          StadiaMapSource(key: 'chave-de-teste', base: provider.uri).load(dark: false, around: servedArea),
          throwsA(MapFailure.unavailable),
        );
      }
      expect(provider.withKey, 6, reason: 'estilo e bloco, três vezes');
      expect(provider.paths, isNot(contains('/destino')));
      expect(other.paths, isEmpty);
    }, _RealHttp());
  });
}

final _sources = <String, StadiaMapSource>{};

class _RealHttp extends HttpOverrides {}

class _Local {
  _Local(this.server) {
    server.listen((request) {
      paths.add(request.uri.path);
      withKey += request.headers.value('authorization') == null ? 0 : 1;
      final target = redirectTo;
      if (target != null) {
        request.response
          ..statusCode = HttpStatus.found
          ..headers.set('location', '$target');
      }
      request.response.close();
    });
  }

  static Future<_Local> start() async => _Local(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer server;
  final paths = <String>[];
  int withKey = 0;
  Uri? redirectTo;
  Uri get uri => Uri.parse('http://127.0.0.1:${server.port}');
}
