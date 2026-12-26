import 'dart:convert';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_providers.dart';
import '../domain/delivery_point.dart';

/// Onde o mapa abre sem local nem candidato: a área atendida (Grande São Paulo e Campinas). Só enquadra.
final servedArea = DeliveryPoint.tryFrom(-23.23, -46.85)!;

enum MapFailure implements Exception {
  /// Sem resposta: rede do aparelho ou do provedor.
  offline,

  /// O provedor respondeu, mas não entrega o mapa (chave, cota, erro).
  unavailable,
}

/// Um mapa pronto para desenhar.
class MapStyle {
  const MapStyle({required this.json, required this.layers, required this.headers, required this.origin});

  /// Estilo em JSON. Nunca leva a chave.
  final String json;

  /// Camadas com dados do mapa: servem para saber se há mapa desenhado num lugar.
  final List<String> layers;

  /// Autorização dos blocos. No cabeçalho, e não na URL, para a chave não aparecer nos logs do mapa nativo.
  final Map<String, String> headers;

  /// Única origem que pode receber [headers]. O estilo pode citar outras.
  final Uri origin;

  @override
  String toString() => 'MapStyle[***]';
}

/// O provedor do mapa de fundo. Recebe a região vista e o IP; nunca o endereço escrito nem dados do lote.
abstract interface class MapSource {
  /// Lança [MapFailure].
  Future<MapStyle> load({required bool dark, required DeliveryPoint around});
}

/// Null sem chave configurada: o ajuste no mapa não aparece.
final mapSourceProvider = Provider<MapSource?>((ref) {
  final config = ref.watch(appConfigProvider);
  final key = config.mapApiKey;
  return key == null ? null : StadiaMapSource(key: key, base: config.mapBaseUrl);
});

/// Stadia Maps, mapa vetorial Alidade Smooth.
///
/// O estilo é entregue até com chave inválida; só os blocos são recusados. Por isso um bloco da região é pedido antes de
/// abrir o mapa: assim chave, cota e rede viram uma mensagem, e não um mapa vazio.
class StadiaMapSource implements MapSource {
  /// Cliente próprio: o do app levaria a sessão da pessoa ao provedor.
  StadiaMapSource({required String key, required this.base, HttpClientAdapter? adapter})
    : _headers = {'Authorization': 'Stadia-Auth $key'},
      _dio = Dio(BaseOptions(connectTimeout: const Duration(seconds: 8), receiveTimeout: const Duration(seconds: 12))) {
    if (adapter != null) {
      _dio.httpClientAdapter = adapter;
    }
  }

  static const _probeZoom = 14;

  final Uri base;
  final Map<String, String> _headers;
  final Dio _dio;

  @override
  Future<MapStyle> load({required bool dark, required DeliveryPoint around}) async {
    final (x, y) = tileOf(around, _probeZoom);
    try {
      final [style, _] = await Future.wait([
        _get('/styles/${dark ? 'alidade_smooth_dark' : 'alidade_smooth'}.json', ResponseType.plain),
        _get('/data/openmaptiles/$_probeZoom/$x/$y.pbf', ResponseType.bytes),
      ]);
      final json = style.data;
      if (json is! String) {
        throw const FormatException('estilo vazio');
      }
      return MapStyle(json: json, layers: _dataLayers(json), headers: _headers, origin: base);
    } on DioException catch (e) {
      throw e.response != null ? MapFailure.unavailable : MapFailure.offline;
    } on FormatException {
      throw MapFailure.unavailable;
    }
  }

  /// `dynamic` de propósito: com outro tipo, o Dio ignora [type] e converte o estilo em JSON.
  Future<Response<dynamic>> _get(String path, ResponseType type) => _dio.getUri<dynamic>(
    base.resolve(path),
    // Sem seguir redirecionamento: o destino poderia ser outro e receber a chave.
    options: Options(headers: _headers, responseType: type, followRedirects: false),
  );

  static List<String> _dataLayers(String json) {
    final style = jsonDecode(json);
    final layers = style is Map ? style['layers'] : null;
    final ids = [
      if (layers is List)
        for (final layer in layers)
          if (layer is Map && layer['source'] != null && layer['id'] is String) layer['id'] as String,
    ];
    return ids.isEmpty ? throw const FormatException('estilo sem camadas') : ids;
  }

  /// Bloco do mapa (Web Mercator) que contém [point].
  static (int, int) tileOf(DeliveryPoint point, int zoom) {
    final n = 1 << zoom;
    final lat = point.lat.clamp(-85.0, 85.0) * math.pi / 180;
    final x = ((point.lng + 180) / 360 * n).floor();
    final y = ((1 - math.log(math.tan(lat) + 1 / math.cos(lat)) / math.pi) / 2 * n).floor();
    return (x.clamp(0, n - 1), y.clamp(0, n - 1));
  }
}
