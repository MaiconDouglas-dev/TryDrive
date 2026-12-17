import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Par de tokens da sessão. O refresh token é rotativo: cada renovação devolve um novo e invalida o anterior.
class SessionTokens {
  const SessionTokens({required this.accessToken, required this.refreshToken});

  final String accessToken;
  final String refreshToken;

  /// Nunca expõe os valores (evita vazar em log por `toString`).
  @override
  String toString() => 'SessionTokens([REDACTED])';
}

/// Tokens e a geração da sessão a que pertencem.
class StoredSession {
  const StoredSession(this.generation, this.tokens);

  final int generation;
  final SessionTokens tokens;

  @override
  String toString() => 'StoredSession($generation, [REDACTED])';
}

/// Onde a sessão fica guardada, com **geração**: cada login ([start]) e cada logout ([clear]) abrem uma geração nova.
/// Operações que começaram numa geração anterior (refresh em voo, repetição de requisição) não podem gravar, apagar
/// nem usar a sessão atual: [rotate] e [clearIfCurrent] só agem se a geração ainda for a mesma (CTO REVIEW 008, M5).
abstract interface class TokenStore {
  /// Geração atual. Muda só em [start] e [clear]; a rotação do refresh mantém a geração.
  int get generation;

  Future<StoredSession?> read();

  /// Login (inclusive troca de conta): grava os tokens numa geração nova e a devolve.
  Future<int> start(SessionTokens tokens);

  /// Rotação do refresh: grava só se [generation] ainda for a atual. Devolve se gravou.
  Future<bool> rotate(int generation, SessionTokens tokens);

  /// Logout: apaga os tokens e abre uma geração nova (descarta o que ainda estiver em voo).
  Future<void> clear();

  /// Refresh rejeitado: apaga só se [generation] ainda for a atual. Devolve se apagou.
  Future<bool> clearIfCurrent(int generation);
}

/// Base comum: geração e cache em memória mudam de forma síncrona (antes de qualquer `await`), e a escrita no
/// armazenamento é serializada, para um logout não ser desfeito por uma gravação atrasada.
abstract class _GenerationalStore implements TokenStore {
  int _generation = 0;
  StoredSession? _cache;
  bool _loaded = false;
  Future<void> _queue = Future.value();

  @override
  int get generation => _generation;

  Future<SessionTokens?> load();

  Future<void> persist(SessionTokens tokens);

  Future<void> erase();

  Future<T> _serial<T>(Future<T> Function() op) {
    final result = _queue.then((_) => op());
    _queue = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  @override
  Future<StoredSession?> read() {
    if (_loaded) {
      return Future.value(_cache);
    }
    final generation = _generation;
    return _serial(() async {
      if (_loaded) {
        return _cache;
      }
      final tokens = await load();
      if (generation == _generation && !_loaded) {
        _cache = tokens == null ? null : StoredSession(_generation, tokens);
        _loaded = true;
      }
      return _cache;
    });
  }

  @override
  Future<int> start(SessionTokens tokens) {
    final generation = ++_generation;
    _cache = StoredSession(generation, tokens);
    _loaded = true;
    return _serial(() => persist(tokens)).then((_) => generation);
  }

  @override
  Future<bool> rotate(int generation, SessionTokens tokens) async {
    if (generation != _generation || _cache == null) {
      return false;
    }
    _cache = StoredSession(generation, tokens);
    await _serial(() => persist(tokens));
    return true;
  }

  @override
  Future<void> clear() {
    _generation++;
    _cache = null;
    _loaded = true;
    return _serial(erase);
  }

  @override
  Future<bool> clearIfCurrent(int generation) async {
    if (generation != _generation) {
      return false;
    }
    await clear();
    return true;
  }
}

/// Keychain (iOS, acessível só neste aparelho após o 1º desbloqueio) e Keystore (Android, RSA OAEP + AES-GCM).
/// O Android tem backup automático desligado no manifesto para o token não sair do aparelho.
class SecureTokenStore extends _GenerationalStore {
  SecureTokenStore([FlutterSecureStorage? storage])
    : _storage =
          storage ??
          const FlutterSecureStorage(
            iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
          );

  static const _accessKey = 'session.access_token';
  static const _refreshKey = 'session.refresh_token';

  final FlutterSecureStorage _storage;

  @override
  Future<SessionTokens?> load() async {
    final access = await _storage.read(key: _accessKey);
    final refresh = await _storage.read(key: _refreshKey);
    return access == null || refresh == null ? null : SessionTokens(accessToken: access, refreshToken: refresh);
  }

  @override
  Future<void> persist(SessionTokens tokens) async {
    await _storage.write(key: _accessKey, value: tokens.accessToken);
    await _storage.write(key: _refreshKey, value: tokens.refreshToken);
  }

  @override
  Future<void> erase() async {
    await _storage.delete(key: _accessKey);
    await _storage.delete(key: _refreshKey);
  }
}

/// Para testes: mesma semântica de geração, sem armazenamento.
class InMemoryTokenStore extends _GenerationalStore {
  InMemoryTokenStore([this._initial]);

  final SessionTokens? _initial;

  @override
  Future<SessionTokens?> load() async => _initial;

  @override
  Future<void> persist(SessionTokens tokens) async {}

  @override
  Future<void> erase() async {}
}
