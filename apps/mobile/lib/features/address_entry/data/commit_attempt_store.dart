import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../routes/application/home_providers.dart' show clockProvider;
import '../domain/commit_attempt.dart';

final commitAttemptStoreProvider = Provider<CommitAttemptStore>(
  (ref) => PreferencesCommitAttemptStore(now: ref.watch(clockProvider)),
);

/// Confirmação enviada e ainda sem resultado, guardada no aparelho para sobreviver ao fechamento do app (US-1220).
///
/// Um registro por conta, só com identificadores: nada de endereço, foto, token ou texto da lista. É gravado **antes** do
/// envio e sai quando o servidor decide a tentativa, quando a pessoa descarta a lista ou depois de [retention]. Sair da
/// conta não o apaga: a dúvida continua valendo quando a mesma conta voltar.
abstract class CommitAttemptStore {
  CommitAttemptStore({required this._now});

  /// Prazo de um registro que ninguém resolveu nem descartou.
  static const retention = Duration(days: 30);
  static const _version = 1;

  final DateTime Function() _now;
  Future<void> _queue = Future.value();

  Future<Map<String, String>> readAll();
  Future<void> write(String account, String record);
  Future<void> erase(String account);

  /// Tentativa pendente da [account]. Limpa os registros vencidos ou ilegíveis de qualquer conta.
  Future<CommitAttempt?> load(String account) => _serial(() async {
    CommitAttempt? pending;
    for (final MapEntry(key: owner, value: record) in (await readAll()).entries) {
      final attempt = _decode(record);
      if (attempt == null) {
        await erase(owner);
      } else if (owner == account) {
        pending = attempt;
      }
    }
    return pending;
  });

  /// Lança se não gravou: quem chama não pode enviar a confirmação.
  Future<void> save(String account, CommitAttempt attempt) => _serial(
    () => write(
      account,
      jsonEncode({
        'v': _version,
        'at': _now().toUtc().toIso8601String(),
        'key': attempt.key,
        'batch': attempt.batchId,
        'route': attempt.routeId,
        'version': attempt.version,
        'policy': attempt.policy,
      }),
    ),
  );

  /// Apaga o registro da [account]; com [key], só se ainda for o dessa tentativa.
  Future<void> remove(String account, {String? key}) => _serial(() async {
    final record = (await readAll())[account];
    if (record != null && (key == null || _decode(record)?.key == key)) {
      await erase(account);
    }
  });

  CommitAttempt? _decode(String record) {
    try {
      if (jsonDecode(record)
          case {
            'v': _version,
            'at': final String at,
            'key': final String key,
            'batch': final String batchId,
            'route': final String routeId,
            'version': final int version,
            'policy': final String policy,
          }
          when _now().difference(DateTime.parse(at)) < retention) {
        return CommitAttempt(key: key, batchId: batchId, routeId: routeId, version: version, policy: policy);
      }
    } on FormatException {
      // registro ilegível: sem os dados da tentativa não há o que recuperar
    }
    return null;
  }

  /// Uma operação por vez, na ordem dos pedidos: apagar a tentativa anterior nunca alcança a seguinte.
  Future<T> _serial<T>(Future<T> Function() operation) {
    final result = _queue.then((_) => operation());
    _queue = result.then<void>((_) {}, onError: (_) {});
    return result;
  }
}

/// Armazenamento comum do app (fora do backup do sistema no Android).
class PreferencesCommitAttemptStore extends CommitAttemptStore {
  PreferencesCommitAttemptStore({required super.now, SharedPreferencesAsync? preferences})
    : _preferences = preferences ?? SharedPreferencesAsync();

  static const _prefix = 'entry.commit_attempt.';

  final SharedPreferencesAsync _preferences;

  @override
  Future<Map<String, String>> readAll() async => {
    for (final key in await _preferences.getKeys())
      if (key.startsWith(_prefix)) key.substring(_prefix.length): await _preferences.getString(key) ?? '',
  };

  @override
  Future<void> write(String account, String record) => _preferences.setString('$_prefix$account', record);

  @override
  Future<void> erase(String account) => _preferences.remove('$_prefix$account');
}

/// Para testes: mesmas regras, em memória, com falha programável.
class InMemoryCommitAttemptStore extends CommitAttemptStore {
  InMemoryCommitAttemptStore({DateTime Function()? now}) : super(now: now ?? DateTime.now);

  final Map<String, String> records = {};
  bool failReads = false;
  bool failWrites = false;

  @override
  Future<Map<String, String>> readAll() async => failReads ? throw StateError('leitura indisponível') : {...records};

  @override
  Future<void> write(String account, String record) async =>
      failWrites ? throw StateError('gravação indisponível') : records[account] = record;

  @override
  Future<void> erase(String account) async =>
      failWrites ? throw StateError('gravação indisponível') : records.remove(account);
}
