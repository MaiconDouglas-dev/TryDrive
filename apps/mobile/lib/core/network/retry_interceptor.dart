import 'dart:math';

import 'package:dio/dio.dart';

import 'replay_policy.dart';

/// Repetição limitada e só onde é segura.
///
/// Repete no máximo [maxRetries] vezes, apenas quando a requisição é segura de repetir (GET/HEAD, ou qualquer método
/// com `Idempotency-Key`, que o backend deduplica, menos os de envio único da [ReplayPolicy]) E a falha é transitória (sem conexão, timeout ou 503). 503 só é
/// repetido se o `Retry-After` couber em [maxRetryAfter]; 429 nunca é repetido automaticamente.
class RetryInterceptor extends Interceptor {
  RetryInterceptor({
    required this._client,
    this.maxRetries = 2,
    this.baseDelay = const Duration(milliseconds: 500),
    this.maxRetryAfter = const Duration(seconds: 5),
    Future<void> Function(Duration)? sleep,
  }) : _sleep = sleep ?? Future<void>.delayed;

  static const _attempt = 'retry.attempt';

  final Dio _client;
  final int maxRetries;
  final Duration baseDelay;
  final Duration maxRetryAfter;
  final Future<void> Function(Duration) _sleep;

  static bool isReplaySafe(RequestOptions options) =>
      const {'GET', 'HEAD'}.contains(options.method.toUpperCase()) ||
      (!ReplayPolicy.isSingleSend(options) && options.headers.keys.any((k) => k.toLowerCase() == 'idempotency-key'));

  @override
  Future<void> onError(DioException err, ErrorInterceptorHandler handler) async {
    final request = err.requestOptions;
    final attempt = (request.extra[_attempt] as int?) ?? 0;
    final delay = _delayFor(err, attempt);
    if (attempt >= maxRetries || !isReplaySafe(request) || delay == null) {
      return handler.next(err);
    }
    await _sleep(delay);
    request.extra[_attempt] = attempt + 1;
    try {
      handler.resolve(await _client.fetch<Object?>(request));
    } on DioException catch (e) {
      handler.next(e);
    }
  }

  Duration? _delayFor(DioException err, int attempt) {
    switch (err.type) {
      case DioExceptionType.connectionError:
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.sendTimeout:
        return baseDelay * pow(2, attempt).toInt();
      case DioExceptionType.badResponse:
        if (err.response?.statusCode != 503) {
          return null;
        }
        final seconds = int.tryParse(err.response?.headers.value('retry-after') ?? '');
        final wait = seconds == null ? baseDelay * pow(2, attempt).toInt() : Duration(seconds: seconds);
        return wait <= maxRetryAfter ? wait : null;
      default:
        return null;
    }
  }
}
