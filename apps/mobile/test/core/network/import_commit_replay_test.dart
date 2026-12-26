import 'package:delivery_intelligence/core/network/retry_interceptor.dart';
import 'package:delivery_intelligence/core/session/auth_interceptor.dart';
import 'package:delivery_intelligence/core/session/token_store.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_adapter.dart';

// US-1218 · ADR-0011. Testes de transporte, sem servidor e sem credenciais reais.
// Destino no projeto: apps/mobile/test/core/network/import_commit_replay_test.dart
const _routes = '/api/v1/routes';
const _route = '00000000-0000-4000-8000-000000000001';
const _batch = '00000000-0000-4000-8000-000000000002';
const _commit = '$_routes/$_route/imports/$_batch/commit';
const _key = 'teste-us-1218-0001';

void main() {
  late Dio dio;
  late FakeAdapter adapter;
  late List<Duration> waits;
  late int refreshes;

  // O segundo envio sempre teria sucesso. Um replay indevido seria observável
  // mesmo que a interface acabasse mostrando uma confirmação bem-sucedida.
  void arrange(Future<ResponseBody> Function(RequestOptions) first) {
    waits = [];
    refreshes = 0;
    var firstCall = true;
    adapter = FakeAdapter((request) async {
      if (firstCall) {
        firstCall = false;
        return first(request);
      }
      return jsonBody(200, {'ok': true});
    });
    dio = fakeDio(adapter);
    dio.interceptors.addAll([
      AuthInterceptor(
        store: InMemoryTokenStore(const SessionTokens(accessToken: 'old-test', refreshToken: 'refresh-test')),
        refresh: (_) async {
          refreshes++;
          return const SessionTokens(accessToken: 'new-test', refreshToken: 'rotated-test');
        },
        retryClient: dio,
        onSessionExpired: () {},
      ),
      RetryInterceptor(client: dio, sleep: (d) async => waits.add(d)),
    ]);
    addTearDown(() => dio.close(force: true));
  }

  Future<Response<Object?>> confirm() => dio.post<Object?>(
    _commit,
    queryParameters: {'onDuplicateParcel': 'REJECT'},
    data: {'version': 7},
    options: Options(headers: {'Idempotency-Key': _key}),
  );

  Future<ResponseBody> timeout(RequestOptions request) async =>
      throw DioException(requestOptions: request, type: DioExceptionType.receiveTimeout);

  Future<ResponseBody> unauthorized(RequestOptions request) async => problem(401, 'UNAUTHORIZED');

  Future<void> expectSingleCommit() async {
    await expectLater(confirm(), throwsA(isA<DioException>()));
    expect(adapter.requests, hasLength(1), reason: 'Apenas a recuperação pode resolver uma confirmação incerta.');
    final sent = adapter.requests.single;
    expect(sent.method, 'POST');
    expect(sent.uri.path, _commit);
    expect(sent.headers['Idempotency-Key'], _key);
    expect(waits, isEmpty);
  }

  test('confirmação com chave e timeout de leitura é enviada uma única vez', () async {
    arrange(timeout);
    await expectSingleCommit();
  });

  test('503 com Retry-After curto não reenvia a confirmação', () async {
    arrange(
      (_) async => problem(
        503,
        'SERVICE_UNAVAILABLE',
        headers: {
          'retry-after': ['2'],
        },
      ),
    );
    await expectSingleCommit();
  });

  test('401 não autoriza reenvio automático da confirmação após refresh', () async {
    arrange(unauthorized);
    await expectSingleCommit();
  });

  test('controle: criação de rota com chave ainda tolera timeout', () async {
    arrange(timeout);
    final result = await dio.post<Object?>(
      _routes,
      data: {'serviceDate': '2026-12-26'},
      options: Options(headers: {'Idempotency-Key': _key}),
    );
    expect(result.statusCode, 200);
    expect(adapter.requests, hasLength(2));
    expect(adapter.requests.map((r) => r.headers['Idempotency-Key']), everyElement(_key));
    expect(waits, hasLength(1));
  });

  test('controle: GET protegido ainda renova a sessão e repete uma vez', () async {
    arrange(unauthorized);
    final result = await dio.get<Object?>('/api/v1/me');
    expect(result.statusCode, 200);
    expect(refreshes, 1);
    expect(adapter.sentAuthorization, ['Bearer old-test', 'Bearer new-test']);
  });
}
