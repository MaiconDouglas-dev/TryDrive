import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_providers.dart';
import '../../../core/api/generated/delivery_api.dart';
import '../../../core/network/api_failure.dart';

final importsRepositoryProvider = Provider<ImportsRepository>(
  (ref) => ImportsRepository(ref.watch(deliveryApiProvider)),
);

/// Lotes de importação (`/api/v1/imports`). O lote existe antes da rota: é verificado aqui e ligado à rota no commit.
class ImportsRepository {
  ImportsRepository(this._api);

  final DeliveryApi _api;

  /// Uma ou várias linhas (uma por endereço). A origem é sempre `PASTE`: o servidor não tem origem "manual".
  Future<BatchResponse> create(String text) => _guard(
    () => _api.addressImport.importCreate(
      body: CreateRequest(source: 'PASTE', text: text),
    ),
  );

  Future<BatchResponse> get(String id, {CancelToken? cancelToken}) =>
      _guard(() => _api.addressImport.importGet(id: id, cancelToken: cancelToken));

  /// Volta a geocodificar as linhas `FAILED` (tentativa prevista pelo servidor).
  Future<BatchResponse> retryGeocoding(String id) => _guard(() => _api.addressImport.importRetryGeocoding(id: id));

  /// Corrige a linha [lineNo] pelo texto, no mesmo lote: o servidor relê a linha e recalcula os problemas.
  /// [version] protege contra mudança concorrente (409 `VERSION_CONFLICT`).
  Future<BatchResponse> fixLine(String id, int lineNo, String text, {int? version}) => _guard(
    () => _api.addressImport.importResolve(
      id: id,
      lineNo: lineNo,
      body: ResolveRequest(resolution: ResolveRequestResolution.fixed, text: text, version: version),
    ),
  );

  /// Tira a linha [lineNo] da rota (`IGNORED`): ela continua guardada no lote, nunca é apagada em silêncio.
  Future<BatchResponse> ignoreLine(String id, int lineNo, {int? version}) => _guard(
    () => _api.addressImport.importResolve(
      id: id,
      lineNo: lineNo,
      body: ResolveRequest(resolution: ResolveRequestResolution.ignored, version: version),
    ),
  );

  static Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } catch (e) {
      throw ApiFailure.from(e);
    }
  }
}
