import 'package:delivery_intelligence/core/session/token_store.dart';

import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_secure_storage.dart';

/// CTO REVIEW 009, M2: o par de tokens é uma unidade. Nenhuma falha pode deixar no aparelho (nem na memória) um par
/// misturado, nem restaurar uma sessão incompleta, nem manter na memória o que não foi salvo.
void main() {
  const a = SessionTokens(accessToken: 'access-a', refreshToken: 'refresh-a');
  const a2 = SessionTokens(accessToken: 'access-a2', refreshToken: 'refresh-a2');
  const b = SessionTokens(accessToken: 'access-b', refreshToken: 'refresh-b');

  /// O que um novo processo (app reaberto) leria do aparelho.
  Future<SessionTokens?> restored(FakeSecureStorage storage) async => (await SecureTokenStore(storage).read())?.tokens;

  bool mixed(SessionTokens? t) => t != null && t.accessToken.substring(7) != t.refreshToken.substring(8);

  // Falha injetada em cada escrita possível da operação (1ª, 2ª…): cobre o formato antigo (duas escritas) e o novo.
  for (final point in [1, 2]) {
    test('login com falha na escrita $point: memória não guarda o que não foi salvo', () async {
      final storage = FakeSecureStorage();
      final store = SecureTokenStore(storage);
      storage.failOnWrite = point;
      var failed = false;
      try {
        await store.start(a);
      } on Object {
        failed = true;
      }
      if (failed) {
        expect(await store.read(), isNull, reason: 'memória não pode ter sessão que não foi salva');
      }
      expect(mixed(await restored(storage)), isFalse);
    });

    test('troca de conta com falha na escrita $point não mistura tokens de A e B', () async {
      final storage = FakeSecureStorage();
      final store = SecureTokenStore(storage);
      await store.start(a);
      storage.failOnWrite = storage.writes + point;
      try {
        await store.start(b);
      } on Object {
        expect(await store.read(), isNull);
      }
      expect(mixed(await restored(storage)), isFalse, reason: 'par restaurado misturado');
    });

    test('renovação com falha na escrita $point não mistura e, se falhou, encerra a sessão', () async {
      final storage = FakeSecureStorage();
      final store = SecureTokenStore(storage);
      final gen = await store.start(a);
      storage.failOnWrite = storage.writes + point;
      bool rotated;
      try {
        rotated = await store.rotate(gen, a2);
      } on SessionPersistenceException {
        rotated = false;
      }
      expect(mixed(await restored(storage)), isFalse, reason: 'par restaurado misturado');
      if (!rotated) {
        expect(await store.read(), isNull, reason: 'refresh antigo já foi trocado no servidor');
        expect(store.generation, isNot(gen), reason: 'pedidos em voo da sessão perdida não podem repetir');
      } else {
        expect((await store.read())!.tokens.refreshToken, 'refresh-a2');
      }
    });
  }

  test('falha real na única escrita: login sobe erro e renovação encerra a sessão', () async {
    final storage = FakeSecureStorage();
    final store = SecureTokenStore(storage);
    storage.failOnWrite = 1;
    await expectLater(store.start(a), throwsA(anything));
    final gen = await store.start(a);
    storage.failOnWrite = storage.writes + 1;
    await expectLater(store.rotate(gen, a2), throwsA(isA<SessionPersistenceException>()));
    expect(await store.read(), isNull);
    expect(await restored(storage), isNull);
  });

  test('falha ao salvar a renovação de A não derruba a sessão de B que entrou no meio', () async {
    final gate = Completer<void>();
    final storage = _SlowStorage(gate);
    final store = SecureTokenStore(storage);
    final gen = await store.start(a);
    storage.failNext = true;
    final rotation = store.rotate(gen, a2);
    await pumpEventQueue();
    final startB = store.start(b);
    gate.complete();
    expect(await rotation, isFalse);
    await startB;
    expect((await store.read())!.tokens.accessToken, 'access-b');
    expect((await restored(storage))!.accessToken, 'access-b');
  });

  test('registro incompleto no aparelho (só um token) não restaura sessão e é apagado', () async {
    final storage = FakeSecureStorage({'session.access_token': 'access-a'});
    expect(await restored(storage), isNull);
    expect(storage.data, isEmpty);
  });

  test('registro corrompido não restaura sessão e é apagado', () async {
    final storage = FakeSecureStorage({'session.v1': '{quebrado'});
    expect(await restored(storage), isNull);
    expect(storage.data, isEmpty);
  });

  test('par salvo no formato antigo (duas chaves) migra para o registro único', () async {
    final storage = FakeSecureStorage({'session.access_token': 'access-a', 'session.refresh_token': 'refresh-a'});
    final tokens = await restored(storage);
    expect(tokens?.refreshToken, 'refresh-a');
    expect(storage.data.keys, ['session.v1']);
    expect(await restored(storage), isNotNull);
  });

  test('o par é gravado numa única escrita', () async {
    final storage = FakeSecureStorage();
    await SecureTokenStore(storage).start(a);
    expect(storage.writes, 1);
    expect(storage.data.keys, ['session.v1']);
    expect(storage.data.values.single, isNot(contains('"generation"')));
  });

  test('logout com falha ao apagar: a memória já saiu e o erro não derruba o app', () async {
    final storage = FakeSecureStorage();
    final store = SecureTokenStore(storage);
    await store.start(a);
    storage.failDeletes = true;
    await store.clear();
    expect(await store.read(), isNull);
  });
}

/// Escrita que espera um sinal e então falha (uma vez): simula Keystore lento com troca de conta no meio.
class _SlowStorage extends FakeSecureStorage {
  _SlowStorage(this.gate);

  final Completer<void> gate;
  bool failNext = false;

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (failNext) {
      failNext = false;
      await gate.future;
      throw StateError('falha ao gravar');
    }
    return super.write(key: key, value: value);
  }
}
