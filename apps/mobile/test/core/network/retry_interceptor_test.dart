import 'package:delivery_intelligence/core/network/retry_interceptor.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_adapter.dart';

void main() {
  late List<Duration> waits;

  Dio build(List<Future<ResponseBody> Function(RequestOptions)> script, FakeAdapter Function(FakeAdapter) keep) {
    var i = 0;
    final adapter = keep(FakeAdapter((r) => script[i < script.length - 1 ? i++ : i](r)));
    final dio = fakeDio(adapter);
    dio.interceptors.add(RetryInterceptor(client: dio, sleep: (d) async => waits.add(d)));
    return dio;
  }

  Future<ResponseBody> offline(RequestOptions r) async =>
      throw DioException.connectionError(requestOptions: r, reason: 'offline');
  Future<ResponseBody> ok(RequestOptions r) async => jsonBody(200, {'ok': true});

  setUp(() => waits = []);

  test('GET sem conexão é repetido com espera exponencial até o limite', () async {
    late FakeAdapter adapter;
    final dio = build([offline, offline, ok], (a) => adapter = a);
    final response = await dio.get<Object?>('/x');
    expect(response.statusCode, 200);
    expect(adapter.requests, hasLength(3));
    expect(waits, [const Duration(milliseconds: 500), const Duration(seconds: 1)]);
  });

  test('desiste depois de maxRetries', () async {
    late FakeAdapter adapter;
    final dio = build([offline], (a) => adapter = a);
    await expectLater(dio.get<Object?>('/x'), throwsA(isA<DioException>()));
    expect(adapter.requests, hasLength(3)); // 1 + 2 repetições
  });

  test('POST sem Idempotency-Key nunca é repetido; com a chave, é', () async {
    late FakeAdapter plain;
    await expectLater(build([offline, ok], (a) => plain = a).post<Object?>('/x'), throwsA(isA<DioException>()));
    expect(plain.requests, hasLength(1));

    late FakeAdapter keyed;
    final response = await build([
      offline,
      ok,
    ], (a) => keyed = a).post<Object?>('/x', options: Options(headers: {'Idempotency-Key': 'abc12345'}));
    expect(response.statusCode, 200);
    expect(keyed.requests, hasLength(2));
    expect(keyed.requests.map((r) => r.headers['Idempotency-Key']).toSet(), {'abc12345'}); // mesma chave
  });

  test('503 respeita Retry-After curto e não espera um Retry-After longo', () async {
    late FakeAdapter shortWait;
    final response = await build([
      (r) async => problem(
        503,
        'OPTIMIZATION_QUEUE_FULL',
        headers: {
          'retry-after': ['2'],
        },
      ),
      ok,
    ], (a) => shortWait = a).get<Object?>('/x');
    expect(response.statusCode, 200);
    expect(waits, [const Duration(seconds: 2)]);
    expect(shortWait.requests, hasLength(2));

    late FakeAdapter longWait;
    await expectLater(
      build([
        (r) async => problem(
          503,
          'X',
          headers: {
            'retry-after': ['30'],
          },
        ),
        ok,
      ], (a) => longWait = a).get<Object?>('/x'),
      throwsA(isA<DioException>()),
    );
    expect(longWait.requests, hasLength(1));
  });

  test('429 e 4xx nunca são repetidos automaticamente', () async {
    for (final status in [400, 401, 404, 409, 429]) {
      late FakeAdapter adapter;
      await expectLater(
        build([
          (r) async => problem(
            status,
            'X',
            headers: {
              'retry-after': ['1'],
            },
          ),
          ok,
        ], (a) => adapter = a).get<Object?>('/x'),
        throwsA(isA<DioException>()),
      );
      expect(adapter.requests, hasLength(1), reason: 'status $status');
    }
  });
}
