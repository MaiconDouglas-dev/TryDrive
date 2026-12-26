import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_providers.dart';
import '../../../core/api/generated/delivery_api.dart';
import '../../../core/network/api_failure.dart';
import '../domain/commit_attempt.dart';
import '../domain/delivery_point.dart';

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

  /// Aceita a linha como está: a pessoa viu as ocorrências e concordou.
  Future<BatchResponse> acceptLine(String id, int lineNo, {int? version}) => _guard(
    () => _api.addressImport.importResolve(
      id: id,
      lineNo: lineNo,
      body: ResolveRequest(resolution: ResolveRequestResolution.accepted, version: version),
    ),
  );

  /// Confirma ([confirmGroup]) ou separa ([standalone]) a [line], repetindo a resolução que ela já tem: assim nenhum
  /// problema de texto é aceito de carona. `FIXED` exige os campos, e eles vão como estão.
  Future<BatchResponse> decideStop(
    String id,
    LineResponse line, {
    bool? confirmGroup,
    bool? standalone,
    int? version,
  }) => _guard(
    () => _api.addressImport.importResolve(
      id: id,
      lineNo: line.lineNo!,
      body: ResolveRequest(
        resolution: switch (line.resolution) {
          LineResponseResolution.fixed => ResolveRequestResolution.fixed,
          LineResponseResolution.accepted => ResolveRequestResolution.accepted,
          _ => ResolveRequestResolution.pending,
        },
        fields: line.resolution == LineResponseResolution.fixed ? line.fields : null,
        confirmGroup: confirmGroup,
        standalone: standalone,
        version: version,
      ),
    ),
  );

  /// Usa o candidato [rank] como local da linha, só neste lote (`remember: false`). Devolve os avisos (`SNAP_FLAG`).
  Future<LocationResponse> chooseCandidate(String id, int lineNo, int rank, {int? version}) => _guard(
    () => _api.location.locationLocate(
      id: id,
      lineNo: lineNo,
      body: LocationRequest(candidateRank: rank, remember: false, version: version),
    ),
  );

  /// Usa [point], escolhido no mapa, como local da linha, só neste lote. O servidor confere a área atendida e o acesso
  /// pela rua antes de gravar. [version] é a da lista que a pessoa estava vendo.
  Future<LocationResponse> placePoint(String id, int lineNo, DeliveryPoint point, {required int version}) => _guard(
    () => _api.location.locationLocate(
      id: id,
      lineNo: lineNo,
      body: LocationRequest(lat: point.lat, lng: point.lng, remember: false, version: version),
    ),
  );

  /// Decide uma confirmação sem resposta (ADR-0011), com os mesmos dados dela. `NOT_APPLIED`: a versão foi encerrada e
  /// nenhum pedido dela grava depois. `COMMITTED`: o lote está em `committedRouteId`. Repetir é seguro.
  Future<RecoveryResponse> recoverCommit(CommitAttempt attempt) => _guard(
    () => _api.addressImport.importRecoverCommit(
      id: attempt.batchId,
      idempotencyKey: attempt.key,
      body: RecoveryRequest(
        routeId: attempt.routeId,
        version: attempt.version,
        onDuplicateParcel: RecoveryRequestOnDuplicateParcel.fromJson(attempt.policy),
      ),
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
