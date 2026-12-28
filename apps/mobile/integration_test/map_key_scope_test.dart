import 'dart:convert';
import 'dart:io';

import 'package:delivery_intelligence/core/design/design.dart';
import 'package:delivery_intelligence/features/address_entry/data/map_source.dart';
import 'package:delivery_intelligence/features/address_entry/presentation/map_surface.dart';
import 'package:delivery_intelligence/l10n/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

/// SDK nativo do mapa de verdade, com dois destinos dentro do próprio aparelho e chave fictícia: só a origem do provedor
/// pode receber a chave (CTO REVIEW 014-B.2-R1). Guarda contagens e presença do cabeçalho, nunca o valor nem a URL.
///
/// `flutter test integration_test/map_key_scope_test.dart -d ID_DO_APARELHO`
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('só a origem do provedor recebe a chave', (tester) async {
    final (provider, other) = (await _Destination.start(), await _Destination.start());
    addTearDown(provider.close);
    addTearDown(other.close);
    provider.other = other;
    StadiaMapSource source() => StadiaMapSource(key: 'chave-ficticia', base: Uri.parse(provider.at('127.0.0.1')));
    final sources = <String, StadiaMapSource>{};

    Future<void> show(List<String> maps) => tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: TdThemes.light(),
          localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('pt'),
          home: Scaffold(
            body: Column(
              children: [
                for (final name in maps)
                  Expanded(
                    key: ValueKey(name),
                    child: MapSurface(
                      source: sources[name] ??= source(),
                      center: null,
                      onPicked: (_, _) {},
                      onLost: () {},
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );

    Future<void> until(String what, bool Function() done) async {
      for (var i = 0; i < 150 && !done(); i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(done(), isTrue, reason: '$what | ${[for (final w in tester.widgetList<Text>(find.byType(Text))) w.data]}');
    }

    bool open() =>
        find.text('Carregando o mapa…').evaluate().isEmpty && find.text('O mapa não abriu').evaluate().isEmpty;
    void step(String name) {
      // ignore: avoid_print
      print('CHAVE ${Platform.operatingSystem} | $name | ${_Destination.report([provider, other])}');
      expect(other.withKey, 0, reason: name);
      expect(provider.inUrl + other.inUrl, 0, reason: name);
    }

    await show(['a']);
    await until('mapa desenhado', open);
    await until(
      'outra origem consultada direto e por redirecionamento',
      () => other.saw(const ['direto', 'porta', 'host', 'sprite']),
    );
    await until('redirecionamento na mesma origem', () => provider.saw(const ['bloco', 'dentro']));
    step('primeira carga, outra origem e redirecionamentos');
    expect(provider.nativeWithoutKey, 0, reason: 'o pedido nativo direto ao provedor leva a chave');

    // O mapa novo abre com o antigo ainda na tela, e o antigo sai em seguida.
    await show(['a', 'b']);
    await tester.pump(const Duration(milliseconds: 50));
    await show(['b']);
    await until('novo mapa desenhado depois da saída do antigo', open);
    step('troca de tela');

    // Fecha cada vez mais tarde: antes do estilo, durante a criação do mapa e com pedidos em andamento.
    for (var i = 0; i < 8; i++) {
      await show(['r$i']);
      for (var frame = 0; frame < i * 2; frame++) {
        await tester.pump(const Duration(milliseconds: 40));
      }
      await show([]);
    }
    await show(['c']);
    await until('mapa desenhado depois de abrir e fechar rápido', open);
    // Pedidos de um mapa que está fechando podem sair já sem chave; o que abriu por último desenhou com ela.
    step('sair e reabrir rápido');

    provider.failing = true;
    await show(['d']);
    await until('falha à vista', () => find.text('O mapa não abriu').evaluate().isNotEmpty);
    step('provedor com erro');
    await show([]);
    await tester.pump(const Duration(seconds: 1));
    step('fim');
  });
}

/// Um destino controlado. O provedor cita e redireciona para [other].
class _Destination {
  _Destination(this._server) {
    _server.listen(_answer);
  }

  static Future<_Destination> start() async => _Destination(await HttpServer.bind(InternetAddress.anyIPv4, 0));

  final HttpServer _server;
  _Destination? other;
  bool failing = false;
  int inUrl = 0;

  /// Quem pediu (HTTP do app ou SDK nativo), o que pediu e se a chave veio.
  final _count = <(String, String, bool), int>{};

  int _sum(bool Function((String, String, bool) k) test) =>
      _count.entries.where((e) => test(e.key)).fold(0, (sum, e) => sum + e.value);
  int get withKey => _sum((k) => k.$3);

  /// No iOS, o pedido redirecionado segue sem a chave mesmo dentro da origem: o bloco falharia, mas nada vaza.
  int get nativeWithoutKey => _sum((k) => k.$1 == 'nativo' && !k.$3 && !(Platform.isIOS && k.$2 == 'dentro'));
  bool saw(List<String> kinds) => kinds.every((kind) => _sum((k) => k.$1 == 'nativo' && k.$2 == kind) > 0);

  static String report(List<_Destination> both) => [
    for (final (i, d) in both.indexed)
      '${i == 0 ? 'provedor' : 'outra origem'}: ${[for (final e in d._count.entries) '${e.key.$1}/${e.key.$2} ${e.key.$3 ? 'com' : 'sem'} chave ${e.value}'].join(', ')}',
  ].join(' | ');

  String at(String host) => 'http://$host:${_server.port}';
  Future<void> close() => _server.close(force: true);

  Future<void> _answer(HttpRequest request) async {
    final path = request.uri.path;
    final kind = path.startsWith('/data') ? 'bloco' : path.split('/')[1].split(RegExp('[.@]')).first;
    final native = !(request.headers.value('user-agent') ?? '').startsWith('Dart');
    final key = request.headers.value('authorization') != null;
    _count.update((native ? 'nativo' : 'http', kind, key), (n) => n + 1, ifAbsent: () => 1);
    inUrl += '${request.uri}'.contains('ficticia') ? 1 : 0;
    final tile = path.split('/').skip(2).join('/');
    final response = request.response..headers.set('cache-control', 'no-store');
    final redirect = switch (kind) {
      'vaiporta' => '${other!.at('127.0.0.1')}/porta/$tile',
      'vaihost' => '${other!.at('localhost')}/host/$tile',
      'vaidentro' => '${at('127.0.0.1')}/dentro/$tile',
      _ => null,
    };
    if (redirect != null) {
      response
        ..statusCode = HttpStatus.found
        ..headers.set('location', redirect);
    } else if (failing && native) {
      response.statusCode = HttpStatus.internalServerError;
    } else if (kind == 'styles') {
      response
        ..headers.contentType = ContentType.json
        ..write(_style());
    } else if (kind == 'sprite') {
      response.statusCode = HttpStatus.notFound;
    } else if (kind == 'bloco' && !key) {
      response.statusCode = HttpStatus.unauthorized;
    } else {
      response.add(_tile);
    }
    await response.close();
  }

  String _style() {
    Map<String, Object> tiles(String base) => {
      'type': 'vector',
      'maxzoom': 14,
      'tiles': ['$base/{z}/{x}/{y}.pbf'],
    };
    final here = at('127.0.0.1');
    final sources = {
      // Outro caminho quando há erro: o SDK mostraria o bloco que já guardou.
      'mapa': tiles(failing ? '$here/data/erro' : '$here/data/openmaptiles'),
      'direto': tiles('${other!.at('127.0.0.1')}/direto'),
      'porta': tiles('$here/vaiporta'),
      'host': tiles('$here/vaihost'),
      'dentro': tiles('$here/vaidentro'),
    };
    return jsonEncode({
      'version': 8,
      'sprite': '${other!.at('127.0.0.1')}/sprite',
      'sources': sources,
      'layers': [
        for (final id in sources.keys)
          {
            'id': id,
            'type': 'fill',
            'source': id,
            // Só a fonte do provedor desenha: o mapa pronto prova que ela respondeu com a chave.
            'source-layer': id == 'mapa' ? 'chao' : 'nada',
            'paint': {'fill-color': '#88aa88'},
          },
      ],
    });
  }

  /// Bloco vetorial com um quadrado que cobre tudo.
  static final _tile = () {
    List<int> field(int no, List<int> data) => [no << 3 | 2, data.length, ...data];
    // MoveTo(0,0) LineTo(4096,0)(0,4096)(-4096,0) ClosePath, em zigue-zague.
    const square = [9, 0, 0, 26, 0x80, 0x40, 0, 0, 0x80, 0x40, 0xFF, 0x3F, 0, 15];
    final feature = [0x18, 3, ...field(4, square)];
    return field(3, [0x78, 2, ...field(1, utf8.encode('chao')), ...field(2, feature), 0x28, 0x80, 0x20]);
  }();
}
