import 'package:dio/dio.dart';

import '../logging/app_logger.dart';

/// Registra só método, caminho (sem query), status e duração. Nunca cabeçalhos nem corpo.
class LoggingInterceptor extends Interceptor {
  LoggingInterceptor(this._logger);

  static const _started = 'log.started';
  final AppLogger _logger;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    options.extra[_started] = DateTime.now().millisecondsSinceEpoch;
    handler.next(options);
  }

  @override
  void onResponse(Response<dynamic> response, ResponseInterceptorHandler handler) {
    _logger.info(_line(response.requestOptions, response.statusCode?.toString() ?? '-'));
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    _logger.warn(_line(err.requestOptions, err.response?.statusCode?.toString() ?? err.type.name));
    handler.next(err);
  }

  String _line(RequestOptions options, String outcome) {
    final started = options.extra[_started] as int?;
    final ms = started == null ? '?' : '${DateTime.now().millisecondsSinceEpoch - started}';
    return 'HTTP ${options.method} ${AppLogger.safePath(options.uri)} -> $outcome (${ms}ms)';
  }
}
