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

/// Onde a sessão fica guardada. Só o [SecureTokenStore] é usado no app; o em memória serve aos testes.
abstract interface class TokenStore {
  Future<SessionTokens?> read();

  Future<void> write(SessionTokens tokens);

  /// Logout, sessão revogada ou refresh rejeitado: apaga os dois tokens.
  Future<void> clear();
}

/// Keychain (iOS, acessível só neste aparelho após o 1º desbloqueio) e Keystore (Android, RSA OAEP + AES-GCM).
/// O Android tem backup automático desligado no manifesto para o token não sair do aparelho.
class SecureTokenStore implements TokenStore {
  SecureTokenStore([FlutterSecureStorage? storage])
    : _storage =
          storage ??
          const FlutterSecureStorage(
            iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
          );

  static const _accessKey = 'session.access_token';
  static const _refreshKey = 'session.refresh_token';

  final FlutterSecureStorage _storage;
  SessionTokens? _cache;

  @override
  Future<SessionTokens?> read() async {
    if (_cache != null) {
      return _cache;
    }
    final access = await _storage.read(key: _accessKey);
    final refresh = await _storage.read(key: _refreshKey);
    if (access == null || refresh == null) {
      return null;
    }
    return _cache = SessionTokens(accessToken: access, refreshToken: refresh);
  }

  @override
  Future<void> write(SessionTokens tokens) async {
    _cache = tokens;
    await _storage.write(key: _accessKey, value: tokens.accessToken);
    await _storage.write(key: _refreshKey, value: tokens.refreshToken);
  }

  @override
  Future<void> clear() async {
    _cache = null;
    await _storage.delete(key: _accessKey);
    await _storage.delete(key: _refreshKey);
  }
}

class InMemoryTokenStore implements TokenStore {
  InMemoryTokenStore([this._tokens]);

  SessionTokens? _tokens;

  @override
  Future<SessionTokens?> read() async => _tokens;

  @override
  Future<void> write(SessionTokens tokens) async => _tokens = tokens;

  @override
  Future<void> clear() async => _tokens = null;
}
