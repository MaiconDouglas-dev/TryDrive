import 'package:delivery_intelligence/core/session/token_store.dart';
import 'package:delivery_intelligence/features/address_entry/data/commit_attempt_store.dart';
import 'package:delivery_intelligence/features/address_entry/domain/commit_attempt.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/app_harness.dart';

/// US-1220: onde a confirmação sem resultado fica guardada.
void main() {
  const attempt = CommitAttempt(key: 'commit-1', batchId: 'lote', routeId: 'rota', version: 3);

  test('nas preferências do app: volta igual numa instância nova e não toca nas outras chaves', () async {
    final prefs = _Preferences()..values['prefs.theme'] = 'light';
    CommitAttemptStore store() => PreferencesCommitAttemptStore(now: DateTime.now, preferences: prefs);
    await store().save('conta-a', attempt);

    final loaded = (await store().load('conta-a') as PendingAttempt).attempt;
    expect(
      (loaded.key, loaded.batchId, loaded.routeId, loaded.version, loaded.policy),
      ('commit-1', 'lote', 'rota', 3, 'REJECT'),
    );
    expect(await store().load('conta-b'), isA<NoAttempt>());
    await store().remove('conta-a');
    expect(prefs.values, {'prefs.theme': 'light'});
  });

  test('apagar a tentativa anterior não alcança a seguinte', () async {
    final store = InMemoryCommitAttemptStore();
    await store.save('conta-a', const CommitAttempt(key: 'commit-2', batchId: 'l', routeId: 'r', version: 1));
    await store.remove('conta-a', key: 'commit-1');
    expect((await store.load('conta-a') as PendingAttempt).attempt.key, 'commit-2');
  });

  test('ausente, vencido, ilegível e erro de leitura são resultados diferentes; as outras contas não mudam', () async {
    var now = DateTime.utc(2026, 12, 26);
    final store = InMemoryCommitAttemptStore(now: () => now);
    expect(await store.load('conta-a'), isA<NoAttempt>());

    await store.save('conta-a', attempt);
    final valid = store.records['conta-a']!;
    for (final broken in [
      '',
      'não é json',
      '[]',
      valid.replaceFirst('"v":1', '"v":2'),
      valid.replaceFirst('"version":3', '"version":"3"'),
      valid.replaceFirst('2026-12-26', 'ontem'),
    ]) {
      store.records['conta-b'] = broken;
      expect(await store.load('conta-b'), isA<UnreadableAttempt>(), reason: broken);
      expect(store.records['conta-b'], broken, reason: 'fica guardado');
    }

    store.failReads = true;
    await expectLater(store.load('conta-a'), throwsStateError);
    store.failReads = false;

    now = now.add(CommitAttemptStore.retention);
    await store.load('conta-c');
    expect(store.records.keys, ['conta-a', 'conta-b'], reason: 'abrir outra conta não apaga nada');
    expect(await store.load('conta-a'), isA<NoAttempt>());
    expect(store.records.keys, ['conta-b']);
  });

  test('a conta vem do access token; formato inesperado não identifica ninguém', () {
    String? account(String token) => SessionTokens(accessToken: token, refreshToken: 'r').accountId;
    expect(account(testAccessToken('conta-ção')), 'conta-ção');
    for (final token in ['a', 'a.b.c', 'a.%%%.c', testAccessToken('')]) {
      expect(account(token), isNull, reason: token);
    }
  });
}

class _Preferences implements SharedPreferencesAsync {
  final Map<String, String> values = {};

  @override
  Future<Set<String>> getKeys({Set<String>? allowList}) async => values.keys.toSet();

  @override
  Future<String?> getString(String key) async => values[key];

  @override
  Future<void> setString(String key, String value) async => values[key] = value;

  @override
  Future<void> remove(String key) async => values.remove(key);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
