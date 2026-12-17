import 'package:dio/dio.dart';

import 'token_store.dart';

/// Troca o refresh token atual por um par novo (rotação). Lança [DioException] em caso de falha.
typedef RefreshTokens = Future<SessionTokens> Function(String refreshToken);

/// Uma requisição de uma sessão já encerrada (logout ou troca de conta) foi barrada antes de ser enviada de novo.
class SessionChangedException implements Exception {
  const SessionChangedException();

  @override
  String toString() => 'SessionChangedException';
}

/// Sessão Bearer com refresh rotativo (docs/architecture/MOBILE_IMPLEMENTATION_PLAN.md §4).
///
/// - Anexa o access token só em operações protegidas: o cliente gerado marca as públicas com
///   `extra['openapi.security'] == []`; chamadas técnicas fora do contrato usam [skipAuth].
/// - Cada requisição protegida leva a **geração** da sessão em que nasceu. Se a sessão mudou (logout ou outra conta),
///   ela nunca é repetida nem renovada: uma nova tentativa é barrada com [SessionChangedException], e um refresh
///   antigo não grava nem apaga a sessão nova (CTO REVIEW 008, Missão 5).
/// - Vários 401 simultâneos da mesma sessão disparam **um único** refresh; quem chega depois de a sessão já ter sido
///   renovada só repete com o token novo. Cada requisição é repetida no máximo uma vez.
/// - Refresh rejeitado (400/401) apaga a sessão — se ainda for a mesma — e chama [onSessionExpired]; falha de rede no
///   refresh NÃO apaga a sessão (o usuário não é deslogado por estar sem sinal).
class AuthInterceptor extends Interceptor {
  AuthInterceptor({required this._store, required this._refresh, required this._retryClient, this._onSessionExpired});

  /// Chave de `extra` para chamadas que não levam token (ex.: verificação de saúde do servidor).
  static const skipAuth = 'auth.skip';
  static const _retried = 'auth.retried';
  static const _generation = 'auth.generation';

  final TokenStore _store;
  final RefreshTokens _refresh;
  final Dio _retryClient;
  final void Function()? _onSessionExpired;
  Future<SessionTokens?>? _inFlight;
  int? _inFlightGeneration;

  static bool _isPublic(RequestOptions options) {
    final security = options.extra['openapi.security'];
    return options.extra[skipAuth] == true || (security is List && security.isEmpty);
  }

  @override
  Future<void> onRequest(RequestOptions options, RequestInterceptorHandler handler) async {
    if (_isPublic(options)) {
      return handler.next(options);
    }
    final origin = options.extra[_generation] as int?;
    if (origin != null && origin != _store.generation) {
      // Nova tentativa (refresh ou RetryInterceptor) de uma sessão encerrada: não envia com a sessão atual.
      return handler.reject(_sessionChanged(options));
    }
    final session = await _store.read();
    if (origin != null && origin != session?.generation) {
      return handler.reject(_sessionChanged(options));
    }
    options.extra[_generation] = session?.generation ?? _store.generation;
    if (session != null) {
      options.headers['Authorization'] = 'Bearer ${session.tokens.accessToken}';
    } else {
      options.headers.remove('Authorization');
    }
    handler.next(options);
  }

  @override
  Future<void> onError(DioException err, ErrorInterceptorHandler handler) async {
    final request = err.requestOptions;
    if (err.response?.statusCode != 401 || _isPublic(request) || request.extra[_retried] == true) {
      return handler.next(err);
    }
    final origin = request.extra[_generation] as int?;
    final SessionTokens? tokens;
    try {
      tokens = await _tokensAfter(origin, request.headers['Authorization']);
    } on DioException catch (refreshError) {
      return handler.next(refreshError); // rede/servidor fora no refresh: sessão preservada
    }
    if (tokens == null || origin != _store.generation) {
      return handler.next(err); // sessão encerrada ou trocada: devolve o 401 original
    }
    request.extra[_retried] = true;
    try {
      handler.resolve(await _retryClient.fetch<Object?>(request));
    } on DioException catch (retryError) {
      handler.next(retryError);
    }
  }

  Future<SessionTokens?> _tokensAfter(int? origin, Object? sentAuthorization) async {
    final current = await _store.read();
    if (current == null || origin == null || current.generation != origin) {
      return null;
    }
    if (sentAuthorization != 'Bearer ${current.tokens.accessToken}') {
      return current.tokens; // outra chamada já renovou esta sessão enquanto esta estava no ar
    }
    if (_inFlight == null || _inFlightGeneration != current.generation) {
      _inFlightGeneration = current.generation;
      final renewal = _renew(current);
      _inFlight = renewal;
      renewal.whenComplete(() {
        if (identical(_inFlight, renewal)) {
          _inFlight = null;
          _inFlightGeneration = null;
        }
      }).ignore();
    }
    return _inFlight!;
  }

  Future<SessionTokens?> _renew(StoredSession current) async {
    try {
      final renewed = await _refresh(current.tokens.refreshToken);
      return await _store.rotate(current.generation, renewed) ? renewed : null;
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status == 400 || status == 401) {
        if (await _store.clearIfCurrent(current.generation)) {
          _onSessionExpired?.call();
        }
        return null;
      }
      rethrow;
    }
  }

  static DioException _sessionChanged(RequestOptions options) =>
      DioException(requestOptions: options, type: DioExceptionType.cancel, error: const SessionChangedException());
}
