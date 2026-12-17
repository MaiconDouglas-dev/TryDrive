import 'dart:async';

import 'package:delivery_intelligence/core/network/retry_interceptor.dart';
import 'package:delivery_intelligence/core/session/auth_interceptor.dart';
import 'package:delivery_intelligence/core/session/token_store.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_adapter.dart';

const tokensA = SessionTokens(accessToken: 'access-a', refreshToken: 'refresh-a');
const renewedA = SessionTokens(accessToken: 'access-a2', refreshToken: 'refresh-a2');
const tokensB = SessionTokens(accessToken: 'access-b', refreshToken: 'refresh-b');

/// CTO REVIEW 008, Missão 5: uma resposta ou requisição de uma sessão encerrada nunca pode afetar a sessão seguinte.
void main() {
  late InMemoryTokenStore store;
  late FakeAdapter adapter;
  late Dio dio;
  late Completer<SessionTokens> refreshGate;
  late int expiredCalls;

  Future<void> login(SessionTokens tokens) => store.start(tokens);
  Future<void> logout() => store.clear();

  void build(Future<ResponseBody> Function(RequestOptions) server, {Future<void> Function(Duration)? sleep}) {
    adapter = FakeAdapter(server);
    dio = fakeDio(adapter);
    dio.interceptors.addAll([
      AuthInterceptor(
        store: store,
        retryClient: dio,
        refresh: (_) => refreshGate.future,
        onSessionExpired: () => expiredCalls++,
      ),
      RetryInterceptor(client: dio, sleep: sleep),
    ]);
  }

  setUp(() async {
    store = InMemoryTokenStore();
    await login(tokensA);
    refreshGate = Completer();
    expiredCalls = 0;
  });

  test('A: refresh que termina depois do logout não restaura a sessão', () async {
    build((_) async => problem(401, 'UNAUTHORIZED'));
    final call = dio.get<Object?>('/api/v1/me')..ignore(); // cancelada já no logout (009 M3)
    await pumpEventQueue();
    await logout();
    refreshGate.complete(renewedA);

    await expectLater(call, throwsA(isA<DioException>()));
    expect(await store.read(), isNull);
  });

  test('A: refresh rejeitado de uma sessão antiga não apaga a sessão nova', () async {
    build((_) async => problem(401, 'UNAUTHORIZED'));
    final call = dio.get<Object?>('/api/v1/me')..ignore(); // cancelada já no logout (009 M3)
    await pumpEventQueue();
    await logout();
    await login(tokensB);
    refreshGate.completeError(
      DioException.badResponse(
        statusCode: 401,
        requestOptions: RequestOptions(path: '/api/v1/auth/refresh'),
        response: Response<void>(requestOptions: RequestOptions(path: '/api/v1/auth/refresh'), statusCode: 401),
      ),
    );

    await expectLater(call, throwsA(isA<DioException>()));
    expect((await store.read())?.tokens.accessToken, 'access-b');
    expect(expiredCalls, 0);
  });

  test('B: 401 de uma requisição do usuário A não é repetido com as credenciais do usuário B', () async {
    final pending = Completer<ResponseBody>();
    build((r) => r.headers['Authorization'] == 'Bearer access-a' ? pending.future : Future.value(jsonBody(200, {})));
    final call = dio.post<Object?>('/api/v1/routes', data: <String, Object?>{})..ignore();
    await pumpEventQueue();
    await logout();
    await login(tokensB);
    pending.complete(problem(401, 'UNAUTHORIZED'));

    await expectLater(call, throwsA(isA<DioException>()));
    expect(adapter.sentAuthorization, isNot(contains('Bearer access-b')));
  });

  test('B: falha transitória de A não é repetida depois da troca para B', () async {
    final sleeping = Completer<void>();
    final wake = Completer<void>();
    build(
      (r) async => r.headers['Authorization'] == 'Bearer access-a'
          ? throw DioException.connectionError(requestOptions: r, reason: 'offline')
          : jsonBody(200, {}),
      sleep: (_) {
        sleeping.complete();
        return wake.future;
      },
    );
    final call = dio.get<Object?>('/api/v1/me')..ignore(); // cancelada já no logout (009 M3)
    await sleeping.future;
    await logout();
    await login(tokensB);
    wake.complete();

    await expectLater(call, throwsA(isA<DioException>()));
    expect(adapter.sentAuthorization, isNot(contains('Bearer access-b')));
  });

  test('a mesma sessão continua com refresh único e repetição normal', () async {
    build((r) async => r.headers['Authorization'] == 'Bearer access-a2' ? jsonBody(200, {}) : problem(401, 'X'));
    final calls = [for (var i = 0; i < 3; i++) dio.get<Object?>('/api/v1/me')];
    await pumpEventQueue();
    refreshGate.complete(renewedA);

    final responses = await Future.wait(calls);
    expect(responses.map((r) => r.statusCode), everyElement(200));
    expect((await store.read())?.tokens.refreshToken, 'refresh-a2');
  });
}
