import 'dart:async';

import 'package:delivery_intelligence/core/session/auth_interceptor.dart';
import 'package:delivery_intelligence/core/session/token_store.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_adapter.dart';

const tokensA = SessionTokens(accessToken: 'access-a', refreshToken: 'refresh-a');
const tokensB = SessionTokens(accessToken: 'access-b', refreshToken: 'refresh-b');

Matcher get sessionChanged => isA<DioException>()
    .having((e) => e.type, 'type', DioExceptionType.cancel)
    .having((e) => e.error, 'error', isA<SessionChangedException>());

/// CTO REVIEW 009, M3: uma resposta (sucesso ou erro) de uma sessão encerrada nunca chega à sessão seguinte.
void main() {
  late InMemoryTokenStore store;
  late Dio dio;
  late Completer<ResponseBody> server;
  late int refreshCalls;
  late int expiredCalls;

  setUp(() async {
    store = InMemoryTokenStore();
    await store.start(tokensA);
    server = Completer();
    refreshCalls = 0;
    expiredCalls = 0;
    dio = fakeDio(FakeAdapter((_) => server.future));
    dio.interceptors.add(
      AuthInterceptor(
        store: store,
        retryClient: dio,
        refresh: (_) async {
          refreshCalls++;
          return tokensB;
        },
        onSessionExpired: () => expiredCalls++,
      ),
    );
  });

  Future<void> switchToB() async {
    await store.clear();
    await store.start(tokensB);
  }

  test('200 da conta A que chega depois da troca para B não é entregue', () async {
    final call = dio.get<Object?>('/api/v1/me')..ignore();
    await pumpEventQueue();
    await switchToB();
    server.complete(jsonBody(200, {'email': 'a@example.test'}));
    await expectLater(call, throwsA(sessionChanged));
  });

  test('erro 500 da conta A depois da troca vira cancelamento (não aparece para B)', () async {
    final call = dio.get<Object?>('/api/v1/me')..ignore();
    await pumpEventQueue();
    await switchToB();
    server.complete(problem(500, 'INTERNAL'));
    await expectLater(call, throwsA(sessionChanged));
  });

  test('401 da conta A depois da troca não renova nem expira a sessão de B', () async {
    final call = dio.get<Object?>('/api/v1/me')..ignore();
    await pumpEventQueue();
    await switchToB();
    server.complete(problem(401, 'UNAUTHORIZED'));
    await expectLater(call, throwsA(sessionChanged));
    expect(refreshCalls, 0);
    expect(expiredCalls, 0);
    expect((await store.read())!.tokens.accessToken, 'access-b');
  });

  test('logout cancela na hora os pedidos protegidos ainda no ar', () async {
    final call = dio.get<Object?>('/api/v1/me')..ignore();
    await pumpEventQueue();
    await store.clear();
    await expectLater(call.timeout(const Duration(seconds: 1)), throwsA(sessionChanged));
  });

  test('pedido público no ar não é afetado pela troca de sessão', () async {
    final call = dio.post<Object?>('/api/v1/auth/login', options: Options(extra: {'openapi.security': <Object>[]}));
    await pumpEventQueue();
    await switchToB();
    server.complete(jsonBody(200, {'ok': true}));
    expect((await call).statusCode, 200);
  });

  test('ouvintes de geração são avisados no login e no logout', () async {
    final seen = <int>[];
    void listener() => seen.add(store.generation);
    store.addGenerationListener(listener);
    await store.clear();
    await store.start(tokensB);
    store.removeGenerationListener(listener);
    await store.clear();
    expect(seen, hasLength(2));
  });
}
