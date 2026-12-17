import 'package:dio/dio.dart';

import 'token_store.dart';

/// Troca o refresh token atual por um par novo (rotação). Lança [DioException] em caso de falha.
typedef RefreshTokens = Future<SessionTokens> Function(String refreshToken);

/// Sessão Bearer com refresh rotativo (docs/architecture/MOBILE_IMPLEMENTATION_PLAN.md, "Sessão e segurança").
///
/// - Anexa o access token só em operações protegidas: o cliente gerado marca as públicas com
///   `extra['openapi.security'] == []`; chamadas técnicas fora do contrato usam [skipAuth].
/// - Vários 401 simultâneos disparam **um único** refresh; os demais aguardam o mesmo resultado. Se outra chamada já
///   renovou depois do envio, a requisição só é repetida com o token novo.
/// - Cada requisição é repetida no máximo uma vez. Refresh rejeitado (400/401) apaga a sessão e chama
///   [onSessionExpired]; falha de rede no refresh NÃO apaga a sessão (o usuário não é deslogado por estar sem sinal).
class AuthInterceptor extends Interceptor {
  AuthInterceptor({required this._store, required this._refresh, required this._retryClient, this._onSessionExpired});

  /// Chave de `extra` para chamadas que não levam token (ex.: verificação de saúde do servidor).
  static const skipAuth = 'auth.skip';
  static const _retried = 'auth.retried';

  final TokenStore _store;
  final RefreshTokens _refresh;
  final Dio _retryClient;
  final void Function()? _onSessionExpired;
  Future<SessionTokens?>? _inFlight;

  static bool _isPublic(RequestOptions options) {
    final security = options.extra['openapi.security'];
    return options.extra[skipAuth] == true || (security is List && security.isEmpty);
  }

  @override
  Future<void> onRequest(RequestOptions options, RequestInterceptorHandler handler) async {
    if (!_isPublic(options)) {
      final tokens = await _store.read();
      if (tokens != null) {
        options.headers['Authorization'] = 'Bearer ${tokens.accessToken}';
      }
    }
    handler.next(options);
  }

  @override
  Future<void> onError(DioException err, ErrorInterceptorHandler handler) async {
    final request = err.requestOptions;
    if (err.response?.statusCode != 401 || _isPublic(request) || request.extra[_retried] == true) {
      return handler.next(err);
    }
    final SessionTokens? tokens;
    try {
      tokens = await _tokensAfter(request.headers['Authorization']);
    } on DioException catch (refreshError) {
      return handler.next(refreshError); // rede/servidor fora no refresh: sessão preservada
    }
    if (tokens == null) {
      return handler.next(err); // sessão encerrada
    }
    request.extra[_retried] = true;
    request.headers['Authorization'] = 'Bearer ${tokens.accessToken}';
    try {
      handler.resolve(await _retryClient.fetch<Object?>(request));
    } on DioException catch (retryError) {
      handler.next(retryError);
    }
  }

  Future<SessionTokens?> _tokensAfter(Object? sentAuthorization) async {
    final current = await _store.read();
    if (current == null) {
      return null;
    }
    if (sentAuthorization != 'Bearer ${current.accessToken}') {
      return current; // outra chamada já renovou enquanto esta estava no ar
    }
    return _inFlight ??= _renew(current).whenComplete(() => _inFlight = null);
  }

  Future<SessionTokens?> _renew(SessionTokens current) async {
    try {
      final renewed = await _refresh(current.refreshToken);
      await _store.write(renewed);
      return renewed;
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status == 400 || status == 401) {
        await _store.clear();
        _onSessionExpired?.call();
        return null;
      }
      rethrow;
    }
  }
}
