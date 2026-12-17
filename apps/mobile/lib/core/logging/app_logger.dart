import 'package:flutter/foundation.dart' show debugPrint;

/// Log do app sem dados sensíveis (THREAT_MODEL: tokens, senhas e endereços de destinatários nunca vão para log).
///
/// Só mensagens curtas e metadados técnicos (método, caminho sem query, status, duração). Em release nada é impresso;
/// um coletor de falhas (Sentry etc.) depende de aprovação e passará por [redact].
class AppLogger {
  const AppLogger({this.enabled = true});

  final bool enabled;

  static const _sensitiveKeys = {
    'authorization',
    'accesstoken',
    'refreshtoken',
    'token',
    'password',
    'senha',
    'email',
    'text',
    'street',
    'number',
    'complement',
    'district',
    'postalcode',
    'address',
    'lat',
    'lng',
    'idempotency-key',
  };

  static final _bearer = RegExp(r'Bearer\s+[A-Za-z0-9\-._~+/]+=*', caseSensitive: false);
  static final _jwt = RegExp(r'eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+');

  void info(String message) => _write('INFO', message);

  void warn(String message) => _write('WARN', message);

  void error(String message, [Object? error]) =>
      _write('ERROR', error == null ? message : '$message (${error.runtimeType})');

  void _write(String level, String message) {
    if (enabled) {
      debugPrint('[$level] ${redactText(message)}');
    }
  }

  /// Remove tokens Bearer/JWT de um texto livre.
  static String redactText(String text) =>
      text.replaceAll(_bearer, 'Bearer [REDACTED]').replaceAll(_jwt, '[REDACTED_JWT]');

  /// Cópia de um mapa (cabeçalhos ou corpo JSON) com valores sensíveis mascarados, em qualquer profundidade.
  static Object? redact(Object? value) {
    if (value is Map) {
      return {
        for (final entry in value.entries)
          entry.key: _sensitiveKeys.contains(entry.key.toString().toLowerCase()) ? '[REDACTED]' : redact(entry.value),
      };
    }
    if (value is List) {
      return value.map(redact).toList();
    }
    if (value is String) {
      return redactText(value);
    }
    return value;
  }

  /// Caminho sem query string (query pode conter dados de busca do usuário).
  static String safePath(Uri uri) => uri.path;
}
