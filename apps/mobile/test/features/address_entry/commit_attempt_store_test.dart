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

    final loaded = (await store().load('conta-a'))!;
    expect(
      (loaded.key, loaded.batchId, loaded.routeId, loaded.version, loaded.policy),
      ('commit-1', 'lote', 'rota', 3, 'REJECT'),
    );
    expect(await store().load('conta-b'), isNull);
    await store().remove('conta-a');
    expect(prefs.values, {'prefs.theme': 'light'});
  });

  test('apagar a tentativa anterior não alcança a seguinte', () async {
    final store = InMemoryCommitAttemptStore();
    await store.save('conta-a', const CommitAttempt(key: 'commit-2', batchId: 'l', routeId: 'r', version: 1));
    await store.remove('conta-a', key: 'commit-1');
    expect((await store.load('conta-a'))?.key, 'commit-2');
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
