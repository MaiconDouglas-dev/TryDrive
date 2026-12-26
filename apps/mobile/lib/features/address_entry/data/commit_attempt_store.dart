import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../routes/application/home_providers.dart' show clockProvider;
import '../domain/commit_attempt.dart';

final commitAttemptStoreProvider = Provider<CommitAttemptStore>(
  (ref) => PreferencesCommitAttemptStore(now: ref.watch(clockProvider)),
);

/// O que há guardado para a conta. Erro de leitura do aparelho não é um resultado: [CommitAttemptStore.load] lança.
sealed class StoredAttempt {
  const StoredAttempt();
}

/// Nada guardado, ou só um registro que venceu.
class NoAttempt extends StoredAttempt {
  const NoAttempt();
}

class PendingAttempt extends StoredAttempt {
  const PendingAttempt(this.attempt);

  final CommitAttempt attempt;
}

/// Há um registro, mas ele está corrompido ou num formato que esta versão não conhece. Não prova que o envio falhou:
/// fica guardado até a pessoa descartar.
class UnreadableAttempt extends StoredAttempt {
  const UnreadableAttempt();
}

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

  Future<String?> read(String account);
  Future<void> write(String account, String record);
  Future<void> erase(String account);

  /// O que há guardado para a [account]. Só apaga o registro vencido dela: os de outras contas nem são lidos.
  Future<StoredAttempt> load(String account) => _serial(() async {
    final record = await read(account);
    if (record == null) {
      return const NoAttempt();
    }
    final (attempt, savedAt) = _decode(record) ?? (null, null);
    if (attempt == null || savedAt == null) {
      return const UnreadableAttempt();
    }
    if (_now().difference(savedAt) >= retention) {
      await erase(account);
      return const NoAttempt();
    }
    return PendingAttempt(attempt);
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
    final record = await read(account);
    if (record != null && (key == null || _decode(record)?.$1.key == key)) {
      await erase(account);
    }
  });

  /// A tentativa e a hora em que foi guardada; null se o registro não puder ser entendido.
  static (CommitAttempt, DateTime)? _decode(String record) {
    try {
      if (jsonDecode(record) case {
        'v': _version,
        'at': final String at,
        'key': final String key,
        'batch': final String batchId,
        'route': final String routeId,
        'version': final int version,
        'policy': final String policy,
      }) {
        return (
          CommitAttempt(key: key, batchId: batchId, routeId: routeId, version: version, policy: policy),
          DateTime.parse(at),
        );
      }
    } on FormatException {
      // corrompido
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
  Future<String?> read(String account) => _preferences.getString('$_prefix$account');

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
  Future<String?> read(String account) async => failReads ? throw StateError('leitura indisponível') : records[account];

  @override
  Future<void> write(String account, String record) async =>
      failWrites ? throw StateError('gravação indisponível') : records[account] = record;

  @override
  Future<void> erase(String account) async =>
      failWrites ? throw StateError('gravação indisponível') : records.remove(account);
}
