import 'dart:async';

import 'package:delivery_intelligence/core/session/auth_interceptor.dart';
import 'package:delivery_intelligence/core/session/token_store.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_adapter.dart';
import '../../support/fake_secure_storage.dart';

const oldTokens = SessionTokens(accessToken: 'access-old', refreshToken: 'refresh-old');
const newTokens = SessionTokens(accessToken: 'access-new', refreshToken: 'refresh-new');

void main() {
  late TokenStore store;
  late FakeAdapter adapter;
  late Dio dio;
  late int refreshCalls;
  late int expiredCalls;
  late Completer<SessionTokens> refreshGate;

  /// 200 só com o token novo; 401 com qualquer outro.
  Future<ResponseBody> server(RequestOptions r) async =>
      r.headers['Authorization'] == 'Bearer access-new' ? jsonBody(200, {'ok': true}) : problem(401, 'UNAUTHORIZED');

  void build({required Future<SessionTokens> Function(String) refresh}) {
    adapter = FakeAdapter(server);
    dio = fakeDio(adapter);
    dio.interceptors.add(
      AuthInterceptor(
        store: store,
        retryClient: dio,
        refresh: (token) {
          refreshCalls++;
          expect(token, 'refresh-old');
          return refresh(token);
        },
        onSessionExpired: () => expiredCalls++,
      ),
    );
  }

  setUp(() {
    store = InMemoryTokenStore(oldTokens);
    refreshCalls = 0;
    expiredCalls = 0;
    refreshGate = Completer();
  });

  test('vários 401 simultâneos disparam um único refresh e todas as chamadas seguem com o token novo', () async {
    build(refresh: (_) => refreshGate.future);
    final calls = [for (var i = 0; i < 5; i++) dio.get<Object?>('/api/v1/me')];
    await Future<void>.delayed(Duration.zero);
    refreshGate.complete(newTokens);
    final responses = await Future.wait(calls);

    expect(responses.map((r) => r.statusCode), everyElement(200));
    expect(refreshCalls, 1);
    expect((await store.read())!.tokens.refreshToken, 'refresh-new'); // rotação persistida
    expect(adapter.sentAuthorization.where((a) => a == 'Bearer access-old'), hasLength(5));
    expect(adapter.sentAuthorization.where((a) => a == 'Bearer access-new'), hasLength(5)); // cada uma repetida 1 vez
  });

  test('refresh rejeitado apaga a sessão, avisa uma vez e encerra os pedidos dela', () async {
    build(
      refresh: (_) async => throw DioException.badResponse(
        statusCode: 401,
        requestOptions: RequestOptions(),
        response: Response<void>(requestOptions: RequestOptions(), statusCode: 401),
      ),
    );
    final results = await Future.wait([
      for (var i = 0; i < 3; i++)
        dio
            .get<Object?>('/api/v1/me')
            .then(
              (_) => 0,
              // Pedido de sessão encerrada termina em SessionChangedException (CTO REVIEW 009, M3): -1. A tela de login com
              // "sessão expirada" vem do aviso único (expiredCalls), não do erro de cada pedido.
              onError: (Object e) => e is DioException && e.error is SessionChangedException
                  ? -1
                  : (e as DioException).response!.statusCode!,
            ),
    ]);

    expect(results, everyElement(anyOf(401, -1)));
    expect(refreshCalls, 1);
    expect(expiredCalls, 1);
    expect(await store.read(), isNull);
  });

  test('falha de rede no refresh preserva a sessão (não desloga por falta de sinal)', () async {
    build(
      refresh: (_) async => throw DioException.connectionError(requestOptions: RequestOptions(), reason: 'offline'),
    );
    await expectLater(
      dio.get<Object?>('/api/v1/me'),
      throwsA(isA<DioException>().having((e) => e.type, 'type', DioExceptionType.connectionError)),
    );
    expect(await store.read(), isNotNull);
    expect(expiredCalls, 0);
  });

  test('operação pública não recebe token e um 401 nela não dispara refresh', () async {
    build(refresh: (_) async => newTokens);
    await expectLater(
      dio.post<Object?>('/api/v1/auth/login', options: Options(extra: {'openapi.security': <Object>[]})),
      throwsA(isA<DioException>()),
    );
    expect(adapter.requests.single.headers.containsKey('Authorization'), isFalse);
    expect(refreshCalls, 0);
  });

  test('requisição já repetida que volta 401 não entra em laço de refresh', () async {
    adapter = FakeAdapter((_) async => problem(401, 'UNAUTHORIZED')); // nem o token novo é aceito
    dio = fakeDio(adapter);
    dio.interceptors.add(
      AuthInterceptor(
        store: store,
        retryClient: dio,
        refresh: (_) async {
          refreshCalls++;
          return newTokens;
        },
      ),
    );
    await expectLater(dio.get<Object?>('/api/v1/me'), throwsA(isA<DioException>()));
    expect(refreshCalls, 1);
    expect(adapter.requests, hasLength(2)); // original + uma única repetição
  });

  test('SessionTokens nunca expõe os valores em toString', () {
    expect(oldTokens.toString(), isNot(contains('access-old')));
    expect(oldTokens.toString(), isNot(contains('refresh-old')));
  });

  test('par renovado que não pôde ser salvo encerra a sessão e avisa como expirada (009 M2)', () async {
    final storage = FakeSecureStorage();
    store = SecureTokenStore(storage);
    await store.start(oldTokens);
    storage.failOnWrite = storage.writes + 1;
    build(refresh: (_) async => newTokens);

    await expectLater(dio.get<Object?>('/api/v1/me'), throwsA(isA<DioException>()));
    expect(expiredCalls, 1);
    expect(await store.read(), isNull);
    expect(adapter.sentAuthorization, isNot(contains('Bearer access-new')));
  });
}
