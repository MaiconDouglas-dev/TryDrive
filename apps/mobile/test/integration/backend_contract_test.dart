@Tags(['backend'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:delivery_intelligence/core/api/generated/delivery_api.dart';
import 'package:delivery_intelligence/core/api/api_providers.dart'
    show deliveryApiProvider, refreshTokens, tokenStoreProvider;
import 'package:delivery_intelligence/core/network/api_failure.dart';
import 'package:delivery_intelligence/core/network/retry_interceptor.dart';
import 'package:delivery_intelligence/core/session/auth_interceptor.dart';
import 'package:delivery_intelligence/core/session/token_store.dart';
import 'package:delivery_intelligence/features/address_entry/application/address_entry_controller.dart';
import 'package:delivery_intelligence/features/address_entry/domain/commit_attempt.dart';
import 'package:delivery_intelligence/features/address_entry/data/commit_attempt_store.dart';
import 'package:delivery_intelligence/features/address_entry/data/imports_repository.dart';
import 'package:delivery_intelligence/features/address_entry/domain/address_input.dart';
import 'package:delivery_intelligence/features/address_entry/domain/correction_match.dart';
import 'package:delivery_intelligence/features/address_entry/domain/delivery_point.dart';
import 'package:delivery_intelligence/features/address_entry/domain/stop_review.dart';
import 'package:delivery_intelligence/features/auth/data/auth_repository.dart';
import 'package:delivery_intelligence/features/routes/data/routes_repository.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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

  // Conta única para os casos que só precisam de um usuário: o servidor aceita 30 chamadas de autenticação por minuto.
  Future<String>? shared;
  Future<String> sharedToken() => shared ??= () async {
    final email = 'comum-${DateTime.now().microsecondsSinceEpoch}@example.test';
    final password = randomSecret();
    final publicApi = DeliveryApi(bare());
    await publicApi.auth.authRegister(
      body: RegisterRequest(email: email, password: password),
    );
    return (await publicApi.auth.authLogin(
      body: LoginRequest(email: email, password: password),
    )).accessToken!;
  }();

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
    final result = await routes.commit(route.id!, batch.id!, version: batch.version!, idempotencyKey: newCommitKey());
    expect(result.stopsCreated, 1);
    expect(result.parcelsCreated, 3);

    // Repetir a confirmação do mesmo lote não duplica: o servidor recusa e o lote aponta a rota.
    final again = await routes
        .commit(route.id!, batch.id!, version: batch.version!, idempotencyKey: newCommitKey())
        .then<ApiFailure?>((_) => null, onError: (Object e) => e as ApiFailure);
    expect(again, isA<ConflictFailure>().having((f) => f.code, 'code', 'IMPORT_ALREADY_COMMITTED'));
    expect((await imports.get(batch.id!)).committedRouteId, route.id);

    // "Home recarregada": a lista do dia mostra a rota com o progresso real.
    final day = await routes.listDay(today);
    expect(day, hasLength(1));
    expect(day.single.progress!.stops, 1);
    expect(day.single.progress!.parcels, 3);
  });

  test('correções 3.2.1 (CTO 011-R1): rota idempotente por intenção e linha corrigida no mesmo lote', () async {
    final email = 'r1-${DateTime.now().microsecondsSinceEpoch}@example.test';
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

    // Mesma intenção repetida (resposta perdida): a mesma rota. Outra intenção: outra rota.
    final key = newIntentKey();
    final first = await routes.create(today, idempotencyKey: key);
    final replay = await routes.create(today, idempotencyKey: key);
    expect(replay.id, first.id);
    final other = await routes.create(today, idempotencyKey: newIntentKey());
    expect(other.id, isNot(first.id));
    final reused = await routes
        .create(today.add(const Duration(days: 1)), idempotencyKey: key)
        .then<ApiFailure?>((_) => null, onError: (Object e) => e as ApiFailure);
    expect(reused, isA<ConflictFailure>().having((f) => f.code, 'code', 'IDEMPOTENCY_KEY_REUSED'));
    expect(await routes.listDay(today), hasLength(2));

    // Linha sem número corrigida pelo texto e outra tirada da rota, no mesmo lote (sem lote novo).
    var batch = await imports.create(
      [
        'Pedido: SINT-0101 | Logradouro: Avenida Paulista | Número: 1578 | Cidade: São Paulo | UF: SP | CEP: 01310200',
        'Pedido: SINT-0102 | Logradouro: Avenida Paulista | Cidade: São Paulo | UF: SP | CEP: 01310200',
        'Pedido: SINT-0103 | Logradouro: Avenida Paulista | Número: 1000 | Cidade: São Paulo | UF: SP | CEP: 01310100',
      ].join('\n'),
    );
    final batchId = batch.id!;
    expect(batch.lines![1].status, LineResponseStatus.needsReview);
    batch = await imports.fixLine(
      batchId,
      2,
      'Pedido: SINT-0102 | Logradouro: Avenida Paulista | Número: 1578 | Cidade: São Paulo | UF: SP | CEP: 01310200',
      version: batch.version,
    );
    expect(batch.id, batchId);
    expect(batch.lines![1].fields!.number, '1578');
    expect(batch.lines![1].resolution, LineResponseResolution.fixed);
    batch = await imports.ignoreLine(batchId, 3, version: batch.version);
    expect(batch.lines![2].resolution, LineResponseResolution.ignored);
    final deadline = DateTime.now().add(const Duration(seconds: 60));
    while (batch.readyToCommit != true && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(seconds: 1));
      batch = await imports.get(batchId);
    }
    expect(batch.readyToCommit, isTrue, reason: 'bloqueios: ${batch.blockers}');
    final result = await routes.commit(first.id!, batchId, version: batch.version!, idempotencyKey: newCommitKey());
    expect(result.parcelsCreated, 2);
  });

  test('CTO 012 A2: lote sem encomenda ativa não fica pronto nem é associado', () async {
    final token = await sharedToken();
    final api = DeliveryApi(bare()..options.headers['Authorization'] = 'Bearer $token');
    final imports = ImportsRepository(api);
    final routes = RoutesRepository(api);
    final route = await routes.create(DateTime.now(), idempotencyKey: newIntentKey());

    var batch = await imports.create(
      'Pedido: SINT-0201 | Logradouro: Avenida Paulista | Número: 1578 | Cidade: São Paulo | UF: SP | CEP: 01310200',
    );
    batch = await imports.ignoreLine(batch.id!, 1, version: batch.version);
    expect(batch.readyToCommit, isFalse);
    expect(batch.blockers, contains('NO_ACTIVE_LINES'));
    final refused = await routes
        .commit(route.id!, batch.id!, version: batch.version!, idempotencyKey: newCommitKey())
        .then<ApiFailure?>((_) => null, onError: (Object e) => e as ApiFailure);
    expect(refused, isA<ConflictFailure>().having((f) => f.code, 'code', 'IMPORT_NOT_READY'));
    expect((await imports.get(batch.id!)).committedRouteId, isNull);
  });

  test('CTO 012-R1, item 2: dois aparelhos na mesma linha — o conteúdo do servidor decide', () async {
    final email = 'r2-${DateTime.now().microsecondsSinceEpoch}@example.test';
    final password = randomSecret();
    final publicApi = DeliveryApi(bare());
    await publicApi.auth.authRegister(
      body: RegisterRequest(email: email, password: password),
    );
    Future<ImportsRepository> device() async {
      final token = (await publicApi.auth.authLogin(
        body: LoginRequest(email: email, password: password),
      )).accessToken!;
      return ImportsRepository(DeliveryApi(bare()..options.headers['Authorization'] = 'Bearer $token'));
    }

    final a = await device();
    final b = await device();
    const tail = 'Cidade: São Paulo | UF: SP | CEP: 01310200';
    const mine = 'Logradouro: Avenida Paulista | Número: 30 | $tail';
    const theirs = 'Logradouro: Avenida Paulista | Número: 31 | $tail';
    final seen = await a.create('Logradouro: Avenida Paulista | Número: 3 | $tail');
    final id = seen.id!;

    // B salva 31; A tenta 30 com a versão antiga.
    await b.fixLine(id, 1, theirs, version: seen.version);
    final refused = await a
        .fixLine(id, 1, mine, version: seen.version)
        .then<ApiFailure?>((_) => null, onError: (Object e) => e as ApiFailure);
    expect(refused, isA<ConflictFailure>().having((f) => f.code, 'code', 'VERSION_CONFLICT'));
    var now = await a.get(id);
    var line = now.lines!.single;
    expect(lineChanged(seen.lines!.single, line), isTrue);
    expect(sameAddress(mine, line.fields), isFalse);
    expect(sameAddress(theirs, line.fields), isTrue);
    expect(sameAddress(lineText(line), line.fields), isTrue, reason: 'o rascunho refeito é o endereço do servidor');

    // A linha tirada por B volta quando A decide usar a sua; texto livre também é reconhecido depois de salvo.
    await b.ignoreLine(id, 1, version: now.version);
    now = await a.get(id);
    expect(now.lines!.single.resolution, LineResponseResolution.ignored);
    const free = 'Avenida Paulista, 30, São Paulo - SP, 01310-200';
    await a.fixLine(id, 1, free, version: now.version);
    line = (await a.get(id)).lines!.single;
    expect(line.resolution, LineResponseResolution.fixed);
    expect(sameAddress(free, line.fields), isTrue);
  });

  // CTO REVIEW 014-B.1. Também usa o motor de rotas local.
  test('014-B.1: ponto manual na segunda linha, versão antiga e ponto fora da área', () async {
    final token = await sharedToken();
    final imports = ImportsRepository(DeliveryApi(bare()..options.headers['Authorization'] = 'Bearer $token'));
    var batch = await imports.create(
      'Avenida Paulista, 1578, São Paulo - SP, 01310-200\nAvenida Paulista, 1912, São Paulo - SP, 01310-200',
    );
    final id = batch.id!;
    final deadline = DateTime.now().add(const Duration(seconds: 30));
    while (isLocating(batch) && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      batch = await imports.get(id);
    }
    final before = batch;
    final location = lineOf(before, 2)!.geo!.location!;
    // Vizinho do local encontrado, com mais casas do que o servidor guarda.
    final point = DeliveryPoint.tryFrom(location.lat! + 0.00001251, location.lng! - 0.00001249)!;

    final answer = await imports.placePoint(id, 2, point, version: before.version!);
    expect(answer.location!.remembered, isFalse);
    batch = await imports.get(id);
    expect(batch.version, answer.location!.batchVersion);
    expect(PlacePoint(2, point).appliedTo(lineOf(batch, 2)), isTrue);
    expect(PlacePoint(1, point).appliedTo(lineOf(batch, 1)), isFalse);
    expect(lineOf(batch, 1)!.toJson(), lineOf(before, 1)!.toJson(), reason: 'a primeira linha não muda');
    expect(lineChanged(lineOf(before, 2), lineOf(batch, 2)), isFalse, reason: 'o endereço digitado fica');
    expect(batch.readyToCommit, isTrue, reason: '${batch.blockers}');

    await expectLater(
      imports.placePoint(id, 2, point, version: before.version!),
      throwsA(isA<ConflictFailure>().having((f) => f.code, 'code', 'VERSION_CONFLICT')),
    );
    // Latitude e longitude trocadas caem fora da área atendida.
    await expectLater(
      imports.placePoint(id, 2, DeliveryPoint.tryFrom(point.lng, point.lat)!, version: batch.version!),
      throwsA(isA<RuleViolationFailure>().having((f) => f.code, 'code', 'OUTSIDE_COVERAGE')),
    );
    expect((await imports.get(id)).version, batch.version, reason: 'recusa não grava');
  });

  // CTO REVIEW 014-A. A escolha de local usa o motor de rotas (OSRM) local; sem ele o servidor responde 503.
  test('014-A: escolher local, confirmar e separar paradas no mesmo lote', () async {
    final token = await sharedToken();
    final api = DeliveryApi(bare()..options.headers['Authorization'] = 'Bearer $token');
    final imports = ImportsRepository(api);
    final routes = RoutesRepository(api);

    // Número que não existe na base: o ponto é aproximado, e por isso o servidor não confirma o grupo sozinho.
    String line(String unit) =>
        'Logradouro: Avenida Paulista | Número: 1577 | Complemento: $unit | Cidade: São Paulo | UF: SP | CEP: 01310200';
    var batch = await imports.create([line('Apto 11'), line('Apto 52'), line('Apto 103')].join('\n'));
    final id = batch.id!;
    Future<void> located() async {
      final deadline = DateTime.now().add(const Duration(seconds: 30));
      while (isLocating(batch) && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        batch = await imports.get(id);
      }
    }

    await located();
    // Linha corrigida pelo texto (FIXED), para provar que os campos sobrevivem à decisão do grupo.
    batch = await imports.fixLine(id, 3, line('Apto 104'), version: batch.version);
    await located();

    for (final no in [1, 2, 3]) {
      final geo = lineOf(batch, no)!.geo!;
      expect(needsLocation(lineOf(batch, no)!), isTrue, reason: '${geo.status}');
      expect(geo.candidates, isNotEmpty);
      final chosen = geo.candidates!.first;
      final answer = await imports.chooseCandidate(id, no, chosen.rank!, version: batch.version);
      expect(answer.location!.remembered, isFalse);
      final before = batch;
      batch = await imports.get(id);
      expect(batch.version, answer.location!.batchVersion);
      expect(ChooseCandidate(no, chosen).appliedTo(lineOf(batch, no)), isTrue);
      expect(lineChanged(lineOf(before, no), lineOf(batch, no)), isFalse, reason: 'só o local mudou');
      expect(placementChanged(lineOf(before, no), lineOf(batch, no)), isTrue);
    }
    expect(batch.blockers, ['GROUP_NOT_CONFIRMED']);
    expect(pendingGroups(batch).single.lineNos, [1, 2, 3]);
    expect(batch.stats!.stops, 1);

    // Separa a terceira; confirma as outras duas, uma por vez.
    batch = await imports.decideStop(id, lineOf(batch, 3)!, standalone: true, version: batch.version);
    expect(lineOf(batch, 3)!.resolution, LineResponseResolution.fixed);
    expect(lineOf(batch, 3)!.fields!.complement, 'Apto 104');
    expect(needsLocation(lineOf(batch, 3)!), isFalse, reason: 'reenviar os mesmos campos não apaga o local');
    batch = await imports.decideStop(id, lineOf(batch, 1)!, confirmGroup: true, version: batch.version);
    expect(lineOf(batch, 1)!.resolution, LineResponseResolution.pending, reason: 'nada aceito de carona');
    expect(batch.readyToCommit, isFalse);
    batch = await imports.decideStop(id, lineOf(batch, 2)!, confirmGroup: true, version: batch.version);
    expect(batch.readyToCommit, isTrue, reason: '${batch.blockers}');
    expect(batch.stats!.stops, 2);

    final route = await routes.create(DateTime.now());
    final result = await routes.commit(route.id!, id, version: batch.version!, idempotencyKey: newCommitKey());
    expect((result.stopsCreated, result.parcelsCreated), (2, 3));
    final late = await imports
        .chooseCandidate(id, 1, 0)
        .then<ApiFailure?>((_) => null, onError: (Object e) => e as ApiFailure);
    expect(late, isA<ConflictFailure>().having((f) => f.code, 'code', 'IMPORT_ALREADY_COMMITTED'));
  });

  test('ADR-0011: resposta perdida, pedido atrasado e outro aparelho, com o app e o servidor reais', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = null; // o ambiente de testes de tela troca a rede por respostas 400
    final token = await sharedToken();
    final direct = bare()..options.headers['Authorization'] = 'Bearer $token';
    final imports = ImportsRepository(DeliveryApi(direct));
    final routes = RoutesRepository(DeliveryApi(direct));
    final today = DateTime.now();

    // Rede do app, com os mesmos interceptores dele: a confirmação chega e a resposta se perde, ou fica no caminho.
    final network = _LossyCommitAdapter();
    final flaky = bare()..httpClientAdapter = network;
    flaky.interceptors.addAll([
      AuthInterceptor(
        store: InMemoryTokenStore(SessionTokens(accessToken: token, refreshToken: 'sem-uso')),
        refresh: (_) async => fail('a sessão não deveria ser renovada'),
        retryClient: flaky,
      ),
      RetryInterceptor(client: flaky),
    ]);
    final device = InMemoryCommitAttemptStore();
    Future<ProviderContainer> open() async {
      final container = ProviderContainer(
        overrides: [
          deliveryApiProvider.overrideWithValue(DeliveryApi(flaky)),
          commitAttemptStoreProvider.overrideWithValue(device),
          tokenStoreProvider.overrideWithValue(
            InMemoryTokenStore(SessionTokens(accessToken: token, refreshToken: 'sem-uso')),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.listen(addressEntryProvider, (_, _) {});
      await pumpEventQueue();
      return container;
    }

    var container = await open();
    var entry = container.read(addressEntryProvider.notifier);
    AddressEntryState state() => container.read(addressEntryProvider);

    String line(int number, String unit) =>
        'Logradouro: Avenida Paulista | Número: $number | Complemento: $unit | Cidade: São Paulo | UF: SP | CEP: 01310200';
    Future<String> review(List<String> lines, String routeId) async {
      entry
        ..setText(lines.join('\n'))
        ..chooseExisting(routeId);
      await entry.submit();
      final deadline = DateTime.now().add(const Duration(seconds: 12));
      while ((state().batch == null || isLocating(state().batch!)) && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      for (final group in pendingGroups(state().batch!)) {
        await entry.confirmGroup(group.lineNos!);
      }
      expect(state().confirmable, isTrue, reason: '${state().phase} ${state().batch?.blockers} ${state().failure}');
      return state().batch!.id!;
    }

    // 1. O servidor gravou e a resposta se perdeu: o app mostra a rota, sem recriar nem reenviar.
    final first = (await routes.create(today)).id!;
    await review([line(1578, 'Apto 1'), line(1578, 'Apto 2'), line(1912, 'Sala 1'), line(1912, 'Sala 2')], first);
    await entry.confirm(today);
    expect(network.commits, hasLength(1), reason: 'só a recuperação resolve a dúvida');
    expect(network.recoveries, 1);
    expect(state().phase, EntryPhase.done);
    expect((state().outcome?.routeId, state().outcome?.reconciled), (first, true));
    final saved = (await routes.get(first)).progress!;
    expect((saved.parcels, saved.stops), (4, 2));
    entry.finish();

    // 2. O pedido ficou no caminho: a recuperação encerra V, e o pedido que chega depois é recusado.
    network.arrives = false;
    final second = (await routes.create(today)).id!;
    final batchId = await review([line(1578, 'Apto 1')], second);
    final reviewed = state().batch!.version!;
    await entry.confirm(today);
    expect((state().draftLocked, state().confirmable), (false, false));
    expect(state().batch!.version, reviewed + 1);
    expect(network.commits, hasLength(2));
    final late = await direct
        .fetch<Object?>(network.commits.last)
        .then<ApiFailure?>((_) => null, onError: (Object e) => ApiFailure.from(e));
    expect(late, isA<ConflictFailure>().having((f) => f.code, 'code', 'VERSION_CONFLICT'));
    expect((await routes.get(second)).progress!.parcels, 0);

    // 3. Outro aparelho revisa V+1 e confirma: este aparelho, sem resposta, vê a rota dele e não a sua.
    final third = (await routes.create(today)).id!;
    final attempt = CommitAttempt(key: newCommitKey(), batchId: batchId, routeId: second, version: reviewed + 1);
    await routes.commit(third, batchId, version: reviewed + 1, idempotencyKey: newCommitKey());
    final other = await imports.recoverCommit(attempt);
    expect(other.outcome, RecoveryResponseOutcome.committed);
    expect((other.committedRouteId, other.attempt), (third, RecoveryResponseAttempt.other));
    expect((await routes.get(third)).progress!.parcels, 1);

    // 4. O servidor gravou, nada respondeu e o app foi fechado: ao abrir, recupera sem reenviar (US-1220).
    entry.discard();
    network
      ..arrives = true
      ..recoveryAnswers = false;
    final fourth = (await routes.create(today)).id!;
    await review([line(1912, 'Sala 9')], fourth);
    await entry.confirm(today);
    expect((state().commitUncertain, device.records.length), (true, 1));
    container.dispose();
    network.recoveryAnswers = true;
    final sent = network.commits.length;

    container = await open();
    entry = container.read(addressEntryProvider.notifier);
    expect((state().commitUncertain, state().draftLocked), (true, true));
    await entry.checkCommit();
    await pumpEventQueue(); // o registro é apagado sem segurar a tela
    expect((state().phase, state().outcome?.routeId, state().outcome?.reconciled), (EntryPhase.done, fourth, true));
    expect((network.commits.length, device.records.length), (sent, 0));
    expect((await routes.get(fourth)).progress!.parcels, 1);
  });
}

/// Rede real que perde a resposta da confirmação: depois de o servidor gravar ([arrives]) ou antes de o pedido chegar.
class _LossyCommitAdapter implements HttpClientAdapter {
  final HttpClientAdapter _real = IOHttpClientAdapter();
  final List<RequestOptions> commits = [];
  int recoveries = 0;
  bool arrives = true;
  bool recoveryAnswers = true;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? body, Future<void>? cancel) async {
    if (options.path.endsWith('/commit-recovery')) {
      recoveries++;
      if (!recoveryAnswers) {
        throw DioException(requestOptions: options, type: DioExceptionType.receiveTimeout);
      }
    }
    if (!options.path.endsWith('/commit')) {
      return _real.fetch(options, body, cancel);
    }
    commits.add(options);
    if (arrives) {
      final answer = await _real.fetch(options, body, cancel);
      expect(answer.statusCode, 200, reason: 'o servidor gravou');
      await answer.stream.drain<void>();
    }
    throw DioException(requestOptions: options, type: DioExceptionType.receiveTimeout);
  }

  @override
  void close({bool force = false}) => _real.close(force: force);
}
