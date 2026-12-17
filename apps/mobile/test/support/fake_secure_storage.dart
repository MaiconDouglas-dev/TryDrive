import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

/// Keychain/Keystore em memória com falhas programáveis (simula disco cheio, Keystore travado, app morto no meio).
class FakeSecureStorage extends Fake implements FlutterSecureStorage {
  FakeSecureStorage([Map<String, String>? initial]) : data = {...?initial};

  final Map<String, String> data;
  int writes = 0;

  /// Número (1-based) da escrita que deve falhar; a escrita falha **sem** gravar.
  int? failOnWrite;
  bool failDeletes = false;
  bool failReads = false;

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (failReads) throw StateError('keystore indisponível');
    return data[key];
  }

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
    writes++;
    if (writes == failOnWrite) throw StateError('falha ao gravar');
    if (value == null) {
      data.remove(key);
    } else {
      data[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (failDeletes) throw StateError('falha ao apagar');
    data.remove(key);
  }
}
