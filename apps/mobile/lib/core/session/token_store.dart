import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Par de tokens da sessão. O refresh token é rotativo: cada renovação devolve um novo e invalida o anterior.
class SessionTokens {
  const SessionTokens({required this.accessToken, required this.refreshToken});

  final String accessToken;
  final String refreshToken;

  /// Identificador da conta (`sub` do access token), lido no aparelho, sem rede. Só separa dados locais por conta: não
  /// prova identidade, quem confere o token é o servidor. Null se o token não tiver o formato esperado.
  String? get accountId {
    final parts = accessToken.split('.');
    if (parts.length != 3) {
      return null;
    }
    try {
      final claims = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
      return claims is Map && claims['sub'] is String && claims['sub'] != '' ? claims['sub'] as String : null;
    } on FormatException {
      return null;
    }
  }

  /// Nunca expõe os valores (evita vazar em log por `toString`).
  @override
  String toString() => 'SessionTokens([REDACTED])';
}

/// A renovação foi aceita pelo servidor mas o par novo não pôde ser salvo: a sessão foi encerrada (o refresh antigo
/// já não vale no servidor). Quem renovou deve tratar como sessão expirada.
class SessionPersistenceException implements Exception {
  const SessionPersistenceException();

  @override
  String toString() => 'SessionPersistenceException';
}

/// Resultado da limpeza local no logout (CTO REVIEW 010, 1.1). A interface só diz "saiu deste aparelho" quando é
/// verdade.
enum LogoutCleanup {
  /// O registro da sessão foi apagado do aparelho.
  complete,

  /// Não foi possível apagar agora, mas ficou gravado que a sessão foi encerrada (registro de encerramento e/ou marca
  /// fora do armazenamento seguro): ao reabrir, o app não restaura a sessão e tenta apagar e revogar de novo.
  deferred,

  /// Nada pôde ser gravado: a sessão saiu da memória, mas pode reaparecer se o app for reaberto. A tela avisa.
  unverified,
}

/// Marca de "logout pendente" guardada **fora** do armazenamento seguro (que é justamente o que falhou). Não contém
/// token nem dado pessoal: só um booleano.
abstract interface class LogoutMarker {
  Future<bool> isPending();

  Future<void> setPending();

  Future<void> clearPending();
}

class _NoMarker implements LogoutMarker {
  const _NoMarker();

  @override
  Future<bool> isPending() async => false;

  @override
  Future<void> setPending() => Future.error(UnsupportedError('sem marca'));

  @override
  Future<void> clearPending() async {}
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

  /// Rotação do refresh: grava só se [generation] ainda for a atual. Devolve se gravou. Se a gravação falhar, encerra
  /// a sessão e lança [SessionPersistenceException].
  Future<bool> rotate(int generation, SessionTokens tokens);

  /// Logout: apaga os tokens e abre uma geração nova (descarta o que ainda estiver em voo). Diz se a limpeza no
  /// aparelho está garantida ([LogoutCleanup]).
  Future<LogoutCleanup> clear();

  /// Refresh token de uma sessão encerrada cujo registro não pôde ser apagado, para o servidor revogar na próxima
  /// abertura. `null` se não há limpeza pendente ou o token não ficou disponível.
  Future<String?> pendingRevocation();

  /// Há limpeza pendente de um logout anterior (registro de encerramento ou marca)?
  bool get cleanupPending;

  /// Tenta concluir a limpeza pendente: apaga o registro e a marca. Devolve se concluiu.
  Future<bool> completeCleanup();

  /// Refresh rejeitado: apaga só se [generation] ainda for a atual. Devolve se apagou.
  Future<bool> clearIfCurrent(int generation);

  /// Chamado (de forma síncrona) sempre que a geração muda: o AuthInterceptor cancela pedidos da sessão anterior e
  /// os providers de dados do usuário se refazem (`sessionGenerationProvider`).
  void addGenerationListener(void Function() listener);

  void removeGenerationListener(void Function() listener);
}

/// Base comum (CTO REVIEW 008 M5 + 009 M2):
/// - a **geração** muda de forma síncrona (antes de qualquer `await`), para nada em voo agir sobre a sessão nova;
/// - a **memória só recebe um par depois que ele foi salvo** (nunca diverge do aparelho para mais);
/// - o par é salvo numa **única escrita** (ver [SecureTokenStore]); escritas são serializadas.
abstract class _GenerationalStore implements TokenStore {
  _GenerationalStore([LogoutMarker? marker]) : _marker = marker ?? const _NoMarker();

  final LogoutMarker _marker;
  bool _cleanupPending = false;
  String? _pendingRefresh;
  int _generation = 0;
  StoredSession? _cache;
  bool _loaded = false;
  int _pendingWrites = 0;
  Future<void> _queue = Future.value();
  final List<void Function()> _listeners = [];

  @override
  void addGenerationListener(void Function() listener) => _listeners.add(listener);

  @override
  void removeGenerationListener(void Function() listener) => _listeners.remove(listener);

  int _nextGeneration() {
    _generation++;
    for (final listener in List.of(_listeners)) {
      listener();
    }
    return _generation;
  }

  @override
  int get generation => _generation;

  Future<SessionTokens?> load();

  Future<void> persist(SessionTokens tokens);

  Future<void> erase();

  /// Registro de encerramento: substitui a sessão por um registro que nunca restaura (guarda só o refresh para ser
  /// revogado depois). Usado quando apagar falha mas gravar ainda funciona.
  Future<void> writeSignedOut(String? refreshToken);

  /// Lê um registro de encerramento, se for o que está gravado: `(true, refresh)`; senão `(false, null)`.
  Future<(bool, String?)> readSignedOut();

  @override
  bool get cleanupPending => _cleanupPending;

  @override
  Future<String?> pendingRevocation() async => _cleanupPending ? _pendingRefresh : null;

  @override
  Future<bool> completeCleanup() => _serial(() async {
    try {
      await erase();
      await _marker.clearPending();
    } on Object {
      return false;
    }
    _cleanupPending = false;
    _pendingRefresh = null;
    return true;
  });

  Future<T> _serial<T>(Future<T> Function() op) {
    _pendingWrites++;
    final result = _queue.then((_) => op());
    _queue = result.then<void>((_) {}, onError: (_) {}).whenComplete(() => _pendingWrites--);
    return result;
  }

  @override
  Future<StoredSession?> read() {
    if (_loaded && _pendingWrites == 0) {
      return Future.value(_cache);
    }
    final generation = _generation;
    return _serial(() async {
      if (!_loaded && generation == _generation) {
        final (signedOut, refresh) = await readSignedOut();
        var markerPending = false;
        try {
          markerPending = await _marker.isPending();
        } on Object {
          // Marca ilegível: segue pelo registro seguro (não impede o login).
        }
        if (signedOut || markerPending) {
          if (generation == _generation && !_loaded) {
            _cleanupPending = true;
            _pendingRefresh = signedOut ? refresh : await _refreshOfStoredSession();
            _cache = null;
            _loaded = true;
          }
          return _cache;
        }
        final tokens = await load();
        if (generation == _generation && !_loaded) {
          _cache = tokens == null ? null : StoredSession(_generation, tokens);
          _loaded = true;
        }
      }
      return _cache;
    });
  }

  /// Se a gravação falhar, a sessão não começa: memória vazia, registro anterior apagado (melhor esforço) e o erro
  /// sobe para a tela de login avisar. Nunca sobra par de outra conta.
  @override
  Future<int> start(SessionTokens tokens) {
    final previousRefresh = _cache?.tokens.refreshToken;
    _cache = null;
    final generation = _nextGeneration();
    _loaded = true;
    return _serial(() async {
      try {
        await persist(tokens);
      } on Object {
        await _signOutLocally(previousRefresh); // a conta anterior também não pode reaparecer
        rethrow;
      }
      _cleanupPending = false;
      _pendingRefresh = null;
      try {
        await _marker.clearPending(); // senão a sessão nova seria tratada como encerrada ao reabrir (falha segura)
      } on Object {
        // Falha segura: no pior caso o usuário entra de novo após reabrir.
      }
      if (generation == _generation) {
        _cache = StoredSession(generation, tokens);
      }
      return generation;
    });
  }

  /// Se a gravação do par renovado falhar, a sessão termina: o refresh antigo já foi trocado no servidor (reusá-lo
  /// dispararia a detecção de reuso e derrubaria todas as sessões), e o novo não está salvo.
  @override
  Future<bool> rotate(int generation, SessionTokens tokens) async {
    if (generation != _generation || _cache == null) {
      return false;
    }
    return _serial(() async {
      if (generation != _generation) {
        return false;
      }
      try {
        await persist(tokens);
      } on Object {
        if (generation != _generation) {
          return false; // a sessão já tinha mudado (logout/outra conta): não mexe na nova
        }
        _cache = null;
        _nextGeneration();
        _serial(_eraseQuietly).ignore(); // na fila, depois desta operação: o aviso de expirada não espera o disco
        throw const SessionPersistenceException();
      }
      if (generation != _generation) {
        return false;
      }
      _cache = StoredSession(generation, tokens);
      return true;
    });
  }

  /// Logout: a memória sai na hora; falha ao apagar não derruba o app. O refresh também é revogado no servidor
  /// ([AppSession.logout]), então um registro que sobreviva no aparelho não abre sessão (primeira chamada ⇒ expirada).
  ///
  /// Se apagar falhar (Keychain/Keystore travado), a sessão **não pode reaparecer** ao reabrir o app: grava um registro
  /// de encerramento no lugar dela e uma marca fora do armazenamento seguro; na próxima abertura nada é restaurado e
  /// a limpeza e a revogação são tentadas de novo. Só quando nada disso pôde ser gravado o resultado é
  /// [LogoutCleanup.unverified], e a tela avisa (CTO REVIEW 010, 1.1).
  @override
  Future<LogoutCleanup> clear() {
    final refresh = _cache?.tokens.refreshToken ?? _pendingRefresh;
    _cache = null;
    _nextGeneration();
    _loaded = true;
    return _serial(() => _signOutLocally(refresh));
  }

  @override
  Future<bool> clearIfCurrent(int generation) async {
    if (generation != _generation) {
      return false;
    }
    await clear();
    return true;
  }

  Future<LogoutCleanup> _signOutLocally(String? refresh) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        await erase();
        try {
          await _marker.clearPending();
        } on Object {
          // Marca que sobra só impede restaurar: falha segura.
        }
        _cleanupPending = false;
        _pendingRefresh = null;
        return LogoutCleanup.complete;
      } on Object {
        // tenta de novo uma vez (falha transitória) e depois cai para o registro de encerramento
      }
    }
    var recorded = false;
    try {
      await writeSignedOut(refresh);
      recorded = true;
    } on Object {
      // segue para a marca
    }
    try {
      await _marker.setPending();
      recorded = true;
    } on Object {
      // sem marca
    }
    _cleanupPending = true;
    _pendingRefresh = refresh;
    return recorded ? LogoutCleanup.deferred : LogoutCleanup.unverified;
  }

  /// Refresh do registro ainda gravado (marca pendente com registro normal): para revogar no servidor.
  Future<String?> _refreshOfStoredSession() async {
    try {
      return (await load())?.refreshToken;
    } on Object {
      return null;
    }
  }

  Future<void> _eraseQuietly() async {
    try {
      await erase();
    } on Object {
      // Sem detalhe em log (poderia conter dados do armazenamento). O servidor revoga a sessão de qualquer forma.
    }
  }
}

/// Keychain (iOS, acessível só neste aparelho após o 1º desbloqueio) e Keystore (Android, RSA OAEP + AES-GCM).
/// O Android tem backup automático desligado no manifesto para o token não sair do aparelho.
///
/// O par fica num **único registro versionado** (`session.v1`, JSON `{"v":1,"access":…,"refresh":…}`): uma escrita só,
/// então app morto ou falha no meio deixa o par antigo inteiro ou o novo inteiro, nunca misturado. Registro corrompido,
/// de versão desconhecida ou incompleto é apagado e não restaura sessão. O formato antigo (duas chaves, ciclo 3.1.1)
/// migra uma vez.
class SecureTokenStore extends _GenerationalStore {
  SecureTokenStore([FlutterSecureStorage? storage, super.marker])
    : _storage =
          storage ??
          const FlutterSecureStorage(
            iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
          );

  static const _recordKey = 'session.v1';
  static const _version = 1;
  static const _legacyAccessKey = 'session.access_token';
  static const _legacyRefreshKey = 'session.refresh_token';

  final FlutterSecureStorage _storage;

  @override
  Future<SessionTokens?> load() async {
    final raw = await _storage.read(key: _recordKey);
    if (raw != null) {
      final tokens = _decode(raw);
      if (tokens == null) {
        await erase();
      }
      return tokens;
    }
    return _migrateLegacy();
  }

  Future<SessionTokens?> _migrateLegacy() async {
    final access = await _storage.read(key: _legacyAccessKey);
    final refresh = await _storage.read(key: _legacyRefreshKey);
    if (access == null && refresh == null) {
      return null;
    }
    if (access == null || refresh == null || access.isEmpty || refresh.isEmpty) {
      await erase();
      return null;
    }
    final tokens = SessionTokens(accessToken: access, refreshToken: refresh);
    await persist(tokens);
    await _deleteLegacy();
    return tokens;
  }

  @override
  Future<void> writeSignedOut(String? refreshToken) =>
      _storage.write(key: _recordKey, value: jsonEncode({'v': _version, 'signedOut': true, 'refresh': ?refreshToken}));

  @override
  Future<(bool, String?)> readSignedOut() async {
    final raw = await _storage.read(key: _recordKey);
    if (raw == null) {
      return (false, null);
    }
    try {
      final json = jsonDecode(raw);
      if (json is Map && json['v'] == _version && json['signedOut'] == true) {
        final refresh = json['refresh'];
        return (true, refresh is String && refresh.isNotEmpty ? refresh : null);
      }
    } on FormatException {
      // corrompido: load() trata
    }
    return (false, null);
  }

  static SessionTokens? _decode(String raw) {
    try {
      final json = jsonDecode(raw);
      if (json is! Map || json['v'] != _version) {
        return null;
      }
      final access = json['access'];
      final refresh = json['refresh'];
      if (access is! String || refresh is! String || access.isEmpty || refresh.isEmpty) {
        return null;
      }
      return SessionTokens(accessToken: access, refreshToken: refresh);
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> persist(SessionTokens tokens) => _storage.write(
    key: _recordKey,
    value: jsonEncode({'v': _version, 'access': tokens.accessToken, 'refresh': tokens.refreshToken}),
  );

  @override
  Future<void> erase() async {
    await _storage.delete(key: _recordKey);
    await _deleteLegacy();
  }

  Future<void> _deleteLegacy() async {
    await _storage.delete(key: _legacyAccessKey);
    await _storage.delete(key: _legacyRefreshKey);
  }
}

/// Para testes: mesma semântica de geração, sem armazenamento.
class InMemoryTokenStore extends _GenerationalStore {
  InMemoryTokenStore([this._initial]) : super();

  final SessionTokens? _initial;

  @override
  Future<SessionTokens?> load() async => _initial;

  @override
  Future<void> persist(SessionTokens tokens) async {}

  @override
  Future<void> erase() async {}

  @override
  Future<void> writeSignedOut(String? refreshToken) async {}

  @override
  Future<(bool, String?)> readSignedOut() async => (false, null);
}
