import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../domain/whatsapp.dart';

final customerPhoneStoreProvider = Provider<CustomerPhoneStore>((_) => SecureCustomerPhoneStore());

/// Telefones dos clientes do dia, por encomenda (ADR-0013). Ficam só neste aparelho e nunca vão para o servidor.
///
/// Um registro só, de uma conta e de um dia: o de outra conta, de outro dia ou ilegível é apagado ao ser lido.
abstract class CustomerPhoneStore {
  static const _version = 1;

  Future<void> _queue = Future.value();

  Future<String?> read();
  Future<void> write(String record);
  Future<void> erase();

  Future<Map<String, String>> load(String account, DateTime day) => _serial(() => _load(account, day));

  /// Guarda o telefone da encomenda e devolve todos os do dia. Lança se não gravou.
  Future<Map<String, String>> save(String account, DateTime day, String parcelId, String phone) => _serial(() async {
    final phones = {...await _load(account, day), parcelId: phone};
    await write(jsonEncode({'v': _version, 'account': account, 'day': _dayKey(day), 'phones': phones}));
    return phones;
  });

  /// Apaga o que não for de [day]; sem [day], apaga tudo (saída da conta).
  Future<void> purge([DateTime? day]) => _serial(() async {
    final record = await read();
    if (record != null && (day == null || _decode(record)?.day != _dayKey(day))) {
      await erase();
    }
  });

  Future<Map<String, String>> _load(String account, DateTime day) async {
    final record = await read();
    if (record == null) {
      return const {};
    }
    final saved = _decode(record);
    if (saved == null || saved.account != account || saved.day != _dayKey(day)) {
      await erase();
      return const {};
    }
    return saved.phones;
  }

  static ({String account, String day, Map<String, String> phones})? _decode(String record) {
    try {
      if (jsonDecode(record) case {
        'v': _version,
        'account': final String account,
        'day': final String day,
        'phones': final Map<String, Object?> phones,
      }) {
        return (
          account: account,
          day: day,
          phones: {
            for (final MapEntry(:key, :value) in phones.entries)
              if (value is String && parseBrazilianPhone(value) == value) key: value,
          },
        );
      }
    } on FormatException {
      // corrompido
    }
    return null;
  }

  static String _dayKey(DateTime day) => '${day.year}-${day.month}-${day.day}';

  /// Uma operação por vez: um telefone salvo nunca volta depois da limpeza pedida em seguida.
  Future<T> _serial<T>(Future<T> Function() operation) {
    final result = _queue.then((_) => operation());
    _queue = result.then<void>((_) {}, onError: (_) {});
    return result;
  }
}

/// Keychain/Keystore, só neste aparelho, como a sessão.
class SecureCustomerPhoneStore extends CustomerPhoneStore {
  static const _key = 'customer_phones.v1';
  static const _storage = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
  );

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String record) => _storage.write(key: _key, value: record);

  @override
  Future<void> erase() => _storage.delete(key: _key);
}

/// Para testes: mesmas regras, em memória, com falha programável.
class InMemoryCustomerPhoneStore extends CustomerPhoneStore {
  String? record;
  bool failWrites = false;

  @override
  Future<String?> read() async => record;

  @override
  Future<void> write(String record) async =>
      failWrites ? throw StateError('gravação indisponível') : this.record = record;

  @override
  Future<void> erase() async => record = null;
}
