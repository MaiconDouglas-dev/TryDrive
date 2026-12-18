@Tags(['backend'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:delivery_intelligence/core/api/generated/delivery_api.dart';
import 'package:delivery_intelligence/core/api/api_providers.dart' show refreshTokens;
import 'package:delivery_intelligence/core/network/api_failure.dart';
import 'package:delivery_intelligence/core/session/auth_interceptor.dart';
import 'package:delivery_intelligence/core/session/token_store.dart';
import 'package:delivery_intelligence/features/address_entry/data/imports_repository.dart';
import 'package:delivery_intelligence/features/address_entry/domain/address_input.dart';
import 'package:delivery_intelligence/features/auth/data/auth_repository.dart';
import 'package:delivery_intelligence/features/routes/data/routes_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// Chamadas REAIS do cliente gerado contra o backend local (não roda por padrão).
///
///   BACKEND_URL=http://localhost:8080 flutter test --tags backend --dart-define=BACKEND_URL=http://localhost:8080
///
/// Usa um usuário sintético novo a cada execução (e-mail @example.test, senha aleatória); nenhum dado real.
const backendUrl = String.fromEnvironment('BACKEND_URL');

/// Pasta onde o adaptador de e-mail de desenvolvimento grava os e-mails (services/backend/target/dev-mail).
const devOutbox = String.fromEnvironment('DEV_OUTBOX');

void main() {
  final skip = backendUrl.isEmpty ? 'defina --dart-define=BACKEND_URL para rodar contra o backend local' : null;

  Dio bare() => Dio(BaseOptions(baseUrl: backendUrl, connectTimeout: const Duration(seconds: 5)));

  String randomSecret() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!@#%';
    final random = Random.secure();
    return List.generate(24, (_) => chars[random.nextInt(chars.length)]).join();
  }

  test('cadastro, login, chamada protegida e refresh rotativo pelo interceptor', () async {
    final email = 'mobile-${DateTime.now().microsecondsSinceEpoch}@example.test';
    final password = randomSecret();
    final publicApi = DeliveryApi(bare());

    await publicApi.auth.authRegister(
      body: RegisterRequest(email: email, password: password),
    ); // 201
    final login = await publicApi.auth.authLogin(
      body: LoginRequest(email: email, password: password),
    );
    expect(login.accessToken, isNotEmpty);

    // Access token inválido de propósito: o interceptor precisa renovar e repetir sozinho.
    final store = InMemoryTokenStore(SessionTokens(accessToken: 'expired', refreshToken: login.refreshToken!));
    var expired = 0;
    final dio = bare();
    dio.interceptors.add(
      AuthInterceptor(
        store: store,
        retryClient: dio,
        refresh: (token) => refreshTokens(DeliveryApi(bare()), token),
        onSessionExpired: () => expired++,
      ),
    );
    final api = DeliveryApi(dio);

    final mine = await api.entitlement.entitlementMine();
    expect(mine.plan, isNotNull);
    final renewed = (await store.read())!.tokens;
    expect(renewed.refreshToken, isNot(login.refreshToken)); // rotação

    // O refresh antigo não vale mais (servidor detecta reuso).
    final reused = await publicApi.auth
        .authRefresh(body: RefreshRequest(refreshToken: login.refreshToken!))
        .then<ApiFailure?>((_) => null, onError: ApiFailure.from);
    expect(reused, isA<UnauthorizedFailure>());
    expect(expired, 0);
  }, skip: skip);

  test('usuário autenticado não é parâmetro: /me responde só com o token', () async {
    final email = 'mobile-me-${DateTime.now().microsecondsSinceEpoch}@example.test';
    final password = randomSecret();
    final publicApi = DeliveryApi(bare());
    await publicApi.auth.authRegister(
      body: RegisterRequest(email: email, password: password),
    );
    final login = await publicApi.auth.authLogin(
      body: LoginRequest(email: email, password: password),
    );
    final api = DeliveryApi(bare()..options.headers['Authorization'] = 'Bearer ${login.accessToken}');
    final profile = await api.profile.profileGet();
    expect(profile.additionalProperties.containsKey('user'), isFalse);
  }, skip: skip);

  test('servidor fora do ar vira NetworkFailure compreensível', () async {
    final api = DeliveryApi(
      Dio(BaseOptions(baseUrl: 'http://127.0.0.1:9', connectTimeout: const Duration(seconds: 2))),
    );
    final failure = await api.entitlement.entitlementPlans().then<ApiFailure?>((_) => null, onError: ApiFailure.from);
    expect(failure, anyOf(isA<NetworkFailure>(), isA<TimeoutFailure>()));
  }, skip: skip);

  test('recuperação de senha pelo app: pedido, e-mail local, nova senha, sessões antigas encerradas', () async {
    final email = 'mobile-reset-${DateTime.now().microsecondsSinceEpoch}@example.test';
    final old = randomSecret();
    final repository = AuthRepository(DeliveryApi(bare()));
    await repository.register(email, old);
    final before = await repository.login(email, old);

    await repository.requestPasswordReset(email);
    final mail = Directory(devOutbox)
        .listSync()
        .whereType<File>()
        .map((f) => f.readAsStringSync())
        .lastWhere((body) => body.contains(email));
    final token = RegExp(r'^[A-Za-z0-9_-]{43}$', multiLine: true).firstMatch(mail)!.group(0)!;

    final fresh = randomSecret();
    await repository.resetPassword(token, fresh);

    // Token de uso único, senha antiga recusada, refresh antigo revogado, senha nova funciona.
    expect(
      await repository.resetPassword(token, randomSecret()).then<ApiFailure?>((_) => null, onError: ApiFailure.from),
      isA<ValidationFailure>().having((f) => f.code, 'code', 'RESET_TOKEN_INVALID'),
    );
    expect(
      await repository.login(email, old).then<ApiFailure?>((_) => null, onError: ApiFailure.from),
      isA<UnauthorizedFailure>(),
    );
    expect(
      await DeliveryApi(bare()).auth
          .authRefresh(body: RefreshRequest(refreshToken: before.refreshToken))
          .then<ApiFailure?>((_) => null, onError: ApiFailure.from),
      isA<UnauthorizedFailure>(),
    );
    expect((await repository.login(email, fresh)).accessToken, isNotEmpty);
  }, skip: skip ?? (devOutbox.isEmpty ? 'defina --dart-define=DEV_OUTBOX' : null));

  test('login social sem client ID configurado: servidor recusa (503), nonce funciona', () async {
    final repository = AuthRepository(DeliveryApi(bare()));
    expect(await repository.federatedNonce(), hasLength(43));
    expect(
      await repository.loginWithGoogle('a.b.c').then<ApiFailure?>((_) => null, onError: ApiFailure.from),
      isA<UnavailableFailure>().having((f) => f.code, 'code', 'FEDERATED_PROVIDER_UNAVAILABLE'),
    );
  }, skip: skip);
  test('conta (3.1.4): sessões por aparelho, revogação imediata, exportação sem segredos e exclusão real', () async {
    final email = 'conta-${DateTime.now().microsecondsSinceEpoch}@example.test';
    final password = randomSecret();
    final publicApi = DeliveryApi(bare());
    await publicApi.auth.authRegister(
      body: RegisterRequest(email: email, password: password),
    );
    Future<String> login(String device) async => (await publicApi.auth.authLogin(
      body: LoginRequest(email: email, password: password, deviceLabel: device),
    )).accessToken!;
    DeliveryApi as(String token) => DeliveryApi(bare()..options.headers['Authorization'] = 'Bearer $token');
    Future<ApiFailure?> failureOf(Future<Object?> call) =>
        call.then<ApiFailure?>((_) => null, onError: ApiFailure.from);

    final a = as(await login('Aparelho A'));
    final bToken = await login('Aparelho B');
    final b = as(bToken);

    final sessions = await a.account.accountSessions();
    expect(sessions, hasLength(2));
    expect(sessions.where((s) => s.current == true), hasLength(1));
    final other = sessions.firstWhere((s) => s.current != true);
    expect(other.deviceLabel, 'Aparelho B');

    // Encerrar o aparelho B derruba o access token dele na hora, sem esperar expirar.
    await a.account.accountRevokeSession(sessionId: other.id!);
    expect(await failureOf(b.account.accountAccount()), isA<UnauthorizedFailure>());

    // Exportação: dados da própria conta, nenhum segredo no arquivo.
    await a.account.accountReauthenticate(body: ReauthenticateRequest(password: password));
    final export = jsonEncode(await a.account.accountExport());
    expect(export, contains(email));
    for (final secret in [password, bToken, 'password_hash', 'refresh']) {
      expect(export.contains(secret), isFalse, reason: 'exportação não pode conter $secret');
    }

    // Exclusão: confirmação explícita, conta apagada, token e login recusados.
    final deletion = await a.account.accountRequestDeletion(body: DeletionRequest(confirmation: 'EXCLUIR'));
    expect(deletion.status, DeletionResponseStatus.completed);
    expect(await failureOf(a.account.accountAccount()), isA<UnauthorizedFailure>());
    expect(await failureOf(login('Aparelho A')), isA<UnauthorizedFailure>());
  }, skip: skip);

  test('entrada de endereços (3.2.1): lote, localização, rota criada na confirmação e Home recarregada', () async {
    final email = 'entrada-${DateTime.now().microsecondsSinceEpoch}@example.test';
    final password = randomSecret();
    final publicApi = DeliveryApi(bare());
    await publicApi.auth.authRegister(
      body: RegisterRequest(email: email, password: password),
    );
    final token = (await publicApi.auth.authLogin(
      body: LoginRequest(email: email, password: password),
    )).accessToken!;
    final api = DeliveryApi(bare()..options.headers['Authorization'] = 'Bearer $token');
    final imports = ImportsRepository(api);
    final routes = RoutesRepository(api);
    final today = DateTime.now();

    // Dia vazio: nada é criado ao abrir.
    expect(await routes.listDay(today), isEmpty);

    // Três encomendas sintéticas no mesmo endereço, no formato que o formulário do app monta.
    final text = [
      for (final (parcel, unit) in [('SINT-0001', 'Apto 11'), ('SINT-0002', 'Apto 52'), ('SINT-0003', 'Apto 103')])
        AddressInput(
          street: 'Avenida Paulista',
          number: '1578',
          complement: unit,
          city: 'São Paulo',
          state: 'SP',
          postalCode: '01310-200',
          parcelId: parcel,
        ).toLine(),
    ].join('\n');
    var batch = await imports.create(text);
    expect(batch.committedRouteId, isNull);
    expect(await routes.listDay(today), isEmpty, reason: 'o lote existe antes da rota');

    // Campos preservados pelo parser do servidor.
    final fields = batch.lines!.first.fields!;
    expect(fields.street, 'Avenida Paulista');
    expect(fields.number, '1578');
    expect(fields.complement, 'Apto 11');
    expect(fields.postalCode, '01310200');
    expect(fields.parcelId, 'SINT-0001');

    final deadline = DateTime.now().add(const Duration(seconds: 60));
    while (batch.readyToCommit != true && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(seconds: 1));
      batch = await imports.get(batch.id!);
    }
    expect(batch.readyToCommit, isTrue, reason: 'bloqueios: ${batch.blockers}');
    expect(batch.stats!.lines, 3);
    expect(batch.stopGroups, hasLength(1));
    expect(batch.stopGroups!.single.parcels, 3);

    final route = await routes.create(today);
    final result = await routes.commit(route.id!, batch.id!);
    expect(result.stopsCreated, 1);
    expect(result.parcelsCreated, 3);

    // Repetir a confirmação do mesmo lote não duplica: o servidor recusa e o lote aponta a rota.
    final again = await routes
        .commit(route.id!, batch.id!)
        .then<ApiFailure?>((_) => null, onError: (Object e) => e as ApiFailure);
    expect(again, isA<ConflictFailure>().having((f) => f.code, 'code', 'IMPORT_ALREADY_COMMITTED'));
    expect((await imports.get(batch.id!)).committedRouteId, route.id);

    // "Home recarregada": a lista do dia mostra a rota com o progresso real.
    final day = await routes.listDay(today);
    expect(day, hasLength(1));
    expect(day.single.progress!.stops, 1);
    expect(day.single.progress!.parcels, 3);
  });
}
