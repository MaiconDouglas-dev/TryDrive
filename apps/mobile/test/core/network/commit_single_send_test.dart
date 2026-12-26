import 'dart:convert';

import 'package:delivery_intelligence/core/api/api_providers.dart';
import 'package:delivery_intelligence/core/api/generated/delivery_api.dart';
import 'package:delivery_intelligence/core/network/api_failure.dart';
import 'package:delivery_intelligence/core/network/retry_interceptor.dart';
import 'package:delivery_intelligence/core/session/auth_interceptor.dart';
import 'package:delivery_intelligence/core/session/token_store.dart';
import 'package:delivery_intelligence/features/address_entry/data/imports_repository.dart';
import 'package:delivery_intelligence/features/address_entry/domain/commit_attempt.dart';
import 'package:delivery_intelligence/features/routes/data/routes_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/app_harness.dart';
import '../../support/fake_adapter.dart';

// US-1218: a chamada real do app (repositório + cliente gerado) atravessando os interceptores. Complementa
// import_commit_replay_test.dart, que simula o pedido no transporte.
void main() {
  const attempt = CommitAttempt(key: 'tentativa-0001', batchId: 'batch-1', routeId: 'route-1', version: 7);
  const session = SessionTokens(accessToken: 'old-test', refreshToken: 'refresh-test');

  late FakeAdapter adapter;
  late InMemoryTokenStore store;

  /// Mesma ordem de `dioProvider`. [answers] responde em sequência; a última se repete.
  DeliveryApi api(List<Future<ResponseBody> Function(RequestOptions)> answers, {RefreshTokens? refresh}) {
    var i = 0;
    adapter = FakeAdapter((r) => answers[i < answers.length - 1 ? i++ : i](r));
    store = InMemoryTokenStore(session);
    final dio = fakeDio(adapter);
    dio.interceptors.addAll([
      AuthInterceptor(
        store: store,
        refresh: refresh ?? (_) async => const SessionTokens(accessToken: 'new-test', refreshToken: 'rotated-test'),
        retryClient: dio,
      ),
      RetryInterceptor(client: dio, sleep: (_) async {}),
    ]);
    addTearDown(() => dio.close(force: true));
    return DeliveryApi(dio);
  }

  Future<ResponseBody> timeout(RequestOptions r) async =>
      throw DioException(requestOptions: r, type: DioExceptionType.receiveTimeout);
  Future<ResponseBody> busy(RequestOptions _) async => problem(
    503,
    'COMMIT_STATUS_UNKNOWN',
    headers: {
      'retry-after': ['2'],
    },
  );
  Future<ResponseBody> unauthorized(RequestOptions _) async => problem(401, 'UNAUTHORIZED');
  Future<ResponseBody> ok(RequestOptions _) async => jsonBody(200, {'outcome': 'NOT_APPLIED'});

  Future<ApiFailure?> commit(DeliveryApi api) =>
      RoutesRepository(api)
          .commit(attempt.routeId, attempt.batchId, version: attempt.version, idempotencyKey: attempt.key)
          .then<ApiFailure?>((_) => null, onError: (Object e) => e as ApiFailure);

  for (final (name, first, failure) in [
    ('timeout', timeout, isA<TimeoutFailure>()),
    ('503', busy, isA<UnavailableFailure>()),
    ('401 com sessão renovada', unauthorized, isA<UnauthorizedFailure>()),
  ]) {
    test('confirmação com $name: um único envio', () async {
      final sent = api([first, ok]);
      expect(await commit(sent), failure);
      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.single.uri.path, '/api/v1/routes/route-1/imports/batch-1/commit');
    });
  }

  test('401 na confirmação renova a sessão para a próxima ação, sem reenviar', () async {
    final sent = api([unauthorized, ok]);
    await commit(sent);
    expect((await store.read())!.tokens.accessToken, 'new-test');
    expect(await commit(sent), isNull, reason: 'o novo toque usa a sessão renovada');
    expect(adapter.sentAuthorization, ['Bearer old-test', 'Bearer new-test']);
  });

  test('401 com a renovação sem rede: vale a recusa do servidor, e a sessão fica', () async {
    final sent = api(
      [unauthorized, ok],
      refresh: (_) async =>
          throw DioException(requestOptions: RequestOptions(), type: DioExceptionType.connectionError),
    );
    expect(await commit(sent), isA<UnauthorizedFailure>());
    expect(adapter.requests, hasLength(1));
    expect(await store.read(), isNotNull);
  });

  test('a recuperação pode ser repetida, com limite e sempre com os mesmos dados', () async {
    final sent = api([timeout, busy, ok]);
    await ImportsRepository(sent).recoverCommit(attempt);
    expect(adapter.requests, hasLength(3));
    for (final r in adapter.requests) {
      expect(r.uri.path, '/api/v1/imports/batch-1/commit-recovery');
      expect(r.headers['Idempotency-Key'], attempt.key);
      final body = r.data is String ? jsonDecode(r.data as String) : r.data;
      expect(body, {'routeId': 'route-1', 'version': 7, 'onDuplicateParcel': 'REJECT'});
    }

    final down = api([busy]);
    await expectLater(ImportsRepository(down).recoverCommit(attempt), throwsA(isA<UnavailableFailure>()));
    expect(adapter.requests, hasLength(3), reason: 'uma tentativa e duas repetições');
  });

  test('a cadeia de interceptores do app envia a confirmação uma vez', () async {
    adapter = FakeAdapter(timeout);
    final container = ProviderContainer(
      overrides: [
        appConfigProvider.overrideWithValue(devConfig),
        tokenStoreProvider.overrideWithValue(InMemoryTokenStore(session)),
      ],
    );
    addTearDown(container.dispose);
    container.read(dioProvider).httpClientAdapter = adapter;
    expect(await commit(container.read(deliveryApiProvider)), isA<TimeoutFailure>());
    expect(adapter.requests, hasLength(1));
  });
}
