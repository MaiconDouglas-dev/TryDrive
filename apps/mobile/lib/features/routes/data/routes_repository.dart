import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_providers.dart';
import '../../../core/api/generated/delivery_api.dart';
import '../../../core/network/api_failure.dart';

final routesRepositoryProvider = Provider<RoutesRepository>((ref) => RoutesRepository(ref.watch(deliveryApiProvider)));

/// Rotas do entregador (`/api/v1/routes`). Erros saem como [ApiFailure].
///
/// `POST /routes` é idempotente por intenção quando recebe a chave ([create]). O commit não se repete às cegas: com
/// resultado incerto, quem chama usa a recuperação do lote (`ImportsRepository.recoverCommit`).
class RoutesRepository {
  RoutesRepository(this._api);

  final DeliveryApi _api;

  /// Rotas com data de serviço no dia local [day] (o servidor guarda só a data, sem fuso).
  Future<List<RouteSummary>> listDay(DateTime day, {CancelToken? cancelToken}) {
    final date = serviceDate(day);
    return _guard(() => _api.route.routeList(from: date, to: date, cancelToken: cancelToken));
  }

  /// Cria a rota do dia. [idempotencyKey] identifica a intenção: repetir a chave devolve a mesma rota (a resposta
  /// pode ter se perdido); com outro pedido, 409 `IDEMPOTENCY_KEY_REUSED`; rota da chave arquivada, 404.
  Future<RouteDetails> create(DateTime day, {String? idempotencyKey}) => _guard(
    () => _api.route.routeCreate(
      body: RouteRequest(serviceDate: serviceDate(day)),
      idempotencyKey: idempotencyKey,
    ),
  );

  Future<RouteDetails> get(String id) => _guard(() => _api.route.routeGet(id: id));

  /// Liga o lote à rota, na [version] que a pessoa conferiu (outra ⇒ 409 `VERSION_CONFLICT`). [idempotencyKey]
  /// identifica a tentativa. Encomenda já presente na rota ⇒ 409 `PARCEL_ALREADY_IN_ROUTE` (nada gravado).
  Future<CommitResult> commit(String routeId, String batchId, {required int version, required String idempotencyKey}) =>
      _guard(
        () => _api.route.routeCommitImport(
          id: routeId,
          batchId: batchId,
          version: version,
          idempotencyKey: idempotencyKey,
          onDuplicateParcel: RouteCommitImportOnDuplicateParcel.reject,
        ),
      );

  /// `yyyy-MM-dd` da data local.
  static String serviceDate(DateTime day) =>
      '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

  static Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } catch (e) {
      throw ApiFailure.from(e);
    }
  }
}
