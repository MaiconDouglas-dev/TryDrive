import 'dart:async';
import 'dart:convert';
import 'dart:math' show Point;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl_platform_interface/maplibre_gl_platform_interface.dart';

/// O SDK do mapa, simulado abaixo do `maplibre_gl`: o adaptador e o controlador do plugin são os de verdade. Como no SDK,
/// os cabeçalhos valem para o processo inteiro.
class FakeMapSdk {
  FakeMapSdk() {
    final (create, global) = (MapLibrePlatform.createInstance, MapLibreGlobalPlatform.instance);
    MapLibrePlatform.createInstance = () => FakeMapView(this);
    MapLibreGlobalPlatform.instance = _FakeGlobal(this);
    addTearDown(() {
      MapLibrePlatform.createInstance = create;
      MapLibreGlobalPlatform.instance = global;
    });
  }

  final views = <FakeMapView>[];

  /// Chamadas que chegam ao SDK, em ordem.
  final calls = <String>[];
  Map<String, String> _global = {};
  Map<String, String> _custom = {};
  List<String> _filter = [];

  /// URL dos recursos remotos que cada estilo carregado pediu, com a chave presente ou não naquele momento.
  final requests = <({String url, bool key})>[];

  /// Respostas que o teste segura ou faz falhar, por método.
  final _held = <String, List<Completer<void>>>{};
  final failing = <String>{};

  /// Há mapa desenhado onde se pergunta.
  bool drawn = true;

  FakeMapView get view => views.last;

  bool keySentTo(String url) =>
      _global.containsKey('Authorization') ||
      (_custom.containsKey('Authorization') && (_filter.isEmpty || _filter.any((f) => RegExp(f).hasMatch(url))));

  /// A próxima chamada a [method] só responde quando o teste completar.
  Completer<void> hold(String method) {
    final gate = Completer<void>();
    (_held[method] ??= []).add(gate);
    return gate;
  }

  Future<void> _call(String method) async {
    calls.add(method);
    final held = _held[method];
    if (held != null && held.isNotEmpty) {
      await held.removeAt(0).future;
    }
    if (failing.contains(method)) {
      throw PlatformException(code: 'FALHA');
    }
  }

  /// Como o SDK: ler o estilo já dispara os pedidos dos recursos dele.
  void _load(String style) {
    final sources = (jsonDecode(style) as Map)['sources'];
    for (final source in (sources is Map ? sources.values : const <Object?>[])) {
      for (final url in ((source as Map)['tiles'] as List).cast<String>()) {
        requests.add((url: url, key: keySentTo(url)));
      }
    }
  }
}

class FakeMapView extends MapLibrePlatform {
  FakeMapView(this.sdk) {
    sdk.views.add(this);
  }

  final FakeMapSdk sdk;
  bool _built = false;

  /// Pontos do marcador desenhado agora.
  List<LatLng> markers = [];

  /// O estilo terminou de carregar (também quando o SDK o refaz sozinho).
  void styleLoaded() => onMapStyleLoadedPlatform(null);

  void zoomTo(double zoom) => onCameraIdlePlatform(CameraPosition(target: const LatLng(-23.56, -46.65), zoom: zoom));

  void tap(double lat, double lng) =>
      onMapClickPlatform({'point': const Point<double>(200, 200), 'latLng': LatLng(lat, lng)});

  @override
  Widget buildView(
    Map<String, dynamic> creationParams,
    OnPlatformViewCreatedCallback onPlatformViewCreated,
    Set<Factory<OneSequenceGestureRecognizer>>? gestureRecognizers,
  ) {
    if (!_built) {
      _built = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        onPlatformViewCreated(0);
        sdk._load(creationParams['styleString'] as String);
        scheduleMicrotask(styleLoaded);
      });
    }
    return const ColoredBox(color: Color(0xFFEEEEEE), child: SizedBox.expand());
  }

  @override
  Future<void> initPlatform(int id) async {}

  @override
  Future<void> setStyle(String styleString) async {
    await sdk._call('setStyle');
    sdk._load(styleString);
    scheduleMicrotask(styleLoaded);
  }

  @override
  Future<void> setCustomHeaders(Map<String, String> headers, List<String> filter) async {
    final method = headers.isEmpty ? 'clearHeaders' : 'setCustomHeaders';
    if (!sdk.failing.contains(method)) {
      // O SDK atende na ordem de chegada; só o aviso de conclusão pode demorar.
      sdk
        .._custom = headers
        .._filter = filter;
    }
    await sdk._call(method);
  }

  @override
  Future<List<Object?>> queryRenderedFeaturesInRect(Rect rect, List<String> layerIds, String? filter) async {
    // A tela inteira pergunta se o mapa apareceu; uma área pequena, se há mapa sob o dedo.
    await sdk._call(rect.width > 160 ? 'queryScreen' : 'queryTap');
    return sdk.drawn ? [<String, Object?>{}] : [];
  }

  @override
  Future<void> setGeoJsonSource(String sourceId, Map<String, dynamic> geojson) async {
    final features = (geojson['features'] as List).cast<Map<String, dynamic>>();
    await sdk._call(features.isEmpty ? 'unmark' : 'mark');
    markers = [
      for (final f in features)
        if ((f['geometry'] as Map)['coordinates'] case [final num lng, final num lat])
          LatLng(lat.toDouble(), lng.toDouble()),
    ];
  }

  @override
  Future<void> setFeatureForGeoJsonSource(String sourceId, Map<String, dynamic> geojsonFeature) =>
      setGeoJsonSource(sourceId, {
        'features': [geojsonFeature],
      });

  @override
  Future<List<Object?>> getLayerIds() async => [];

  @override
  Future<void> addImage(String name, Uint8List bytes, [bool sdf = false, double? pixelRatio]) => sdk._call('addImage');

  /// Fontes e camadas do marcador: só precisam responder.
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class _FakeGlobal extends MapLibreGlobalPlatform {
  _FakeGlobal(this.sdk);

  final FakeMapSdk sdk;

  @override
  Future<void> setHttpHeaders(Map<String, String> headers) async {
    await sdk._call('setHttpHeaders');
    sdk._global = headers;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}
