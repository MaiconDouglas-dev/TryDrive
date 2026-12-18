import 'package:dio/dio.dart';

/// Falha de uma chamada à API, já traduzida do RFC 9457 (application/problem+json) ou do erro de rede.
///
/// A UI decide a mensagem pelo tipo e pelo [code] estável do backend; nunca exibe `detail` cru nem dados enviados.
sealed class ApiFailure implements Exception {
  const ApiFailure({this.code, this.status});

  /// `code` do Problem Details (ex.: `RELAXATION_OUTDATED`), quando houver.
  final String? code;
  final int? status;

  /// Pode tentar de novo sem mudar nada (rede, timeout, 503, 429 depois do Retry-After).
  bool get isTransient => false;

  static ApiFailure from(Object error) {
    if (error is ApiFailure) {
      return error;
    }
    if (error is! DioException) {
      return const UnexpectedFailure();
    }
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return const TimeoutFailure();
      case DioExceptionType.connectionError:
        return const NetworkFailure();
      case DioExceptionType.cancel:
        return const CancelledFailure();
      case DioExceptionType.badCertificate:
        return const InsecureConnectionFailure();
      case DioExceptionType.badResponse:
      case DioExceptionType.unknown:
        final response = error.response;
        if (response == null) {
          return const NetworkFailure();
        }
        return fromResponse(response.statusCode ?? 0, response.data, response.headers);
    }
  }

  static ApiFailure fromResponse(int status, Object? body, Headers headers) {
    final problem = body is Map ? body : const {};
    final code = problem['code'] is String ? problem['code'] as String : null;
    final field = problem['field'] is String ? problem['field'] as String : null;
    final retryAfter = _retryAfter(headers.value('retry-after'));
    return switch (status) {
      400 => ValidationFailure(
        code: code,
        field: field,
        reason: problem['reason'] is String ? problem['reason'] as String : null,
      ),
      401 => UnauthorizedFailure(code: code),
      403 => ForbiddenFailure(code: code, limit: problem['limit'] is int ? problem['limit'] as int : null),
      404 => NotFoundFailure(code: code),
      409 => ConflictFailure(
        code: code,
        lineNos: [
          for (final n in problem['lineNos'] is List ? problem['lineNos'] as List : const [])
            if (n is int) n,
        ],
        blockers: [
          for (final b in problem['blockers'] is List ? problem['blockers'] as List : const [])
            if (b is String) b,
        ],
      ),
      422 => RuleViolationFailure(code: code),
      429 => RateLimitedFailure(code: code, retryAfter: retryAfter),
      503 => UnavailableFailure(code: code, retryAfter: retryAfter),
      >= 500 => ServerFailure(status: status, code: code),
      _ => UnexpectedFailure(status: status, code: code),
    };
  }

  /// Retry-After em segundos (o backend nunca usa o formato de data HTTP).
  static Duration? _retryAfter(String? raw) {
    final seconds = int.tryParse(raw ?? '');
    return seconds == null || seconds < 0 ? null : Duration(seconds: seconds);
  }

  @override
  String toString() => '$runtimeType(status: $status, code: $code)';
}

final class NetworkFailure extends ApiFailure {
  const NetworkFailure();
  @override
  bool get isTransient => true;
}

final class TimeoutFailure extends ApiFailure {
  const TimeoutFailure();
  @override
  bool get isTransient => true;
}

final class CancelledFailure extends ApiFailure {
  const CancelledFailure();
}

final class InsecureConnectionFailure extends ApiFailure {
  const InsecureConnectionFailure();
}

final class ValidationFailure extends ApiFailure {
  const ValidationFailure({super.code, this.field, this.reason}) : super(status: 400);
  final String? field;

  /// Motivo estável quando o backend informa (ex.: `WEAK_PASSWORD` → `TOO_COMMON`).
  final String? reason;
}

/// Sessão inválida mesmo depois da renovação automática: o usuário precisa entrar de novo.
final class UnauthorizedFailure extends ApiFailure {
  const UnauthorizedFailure({super.code}) : super(status: 401);
}

final class ForbiddenFailure extends ApiFailure {
  const ForbiddenFailure({super.code, this.limit}) : super(status: 403);
  final int? limit;
}

/// Inexistente ou de outro usuário (o backend não distingue, por segurança).
final class NotFoundFailure extends ApiFailure {
  const NotFoundFailure({super.code}) : super(status: 404);
}

final class ConflictFailure extends ApiFailure {
  const ConflictFailure({super.code, this.lineNos = const [], this.blockers = const []}) : super(status: 409);

  /// Linhas do lote envolvidas (ex.: `PARCEL_ALREADY_IN_ROUTE`). Só números: nunca o texto da linha.
  final List<int> lineNos;

  /// Pendências que impedem confirmar o lote (`IMPORT_NOT_READY`).
  final List<String> blockers;
}

final class RuleViolationFailure extends ApiFailure {
  const RuleViolationFailure({super.code}) : super(status: 422);
}

final class RateLimitedFailure extends ApiFailure {
  const RateLimitedFailure({super.code, this.retryAfter}) : super(status: 429);
  final Duration? retryAfter;
  @override
  bool get isTransient => true;
}

final class UnavailableFailure extends ApiFailure {
  const UnavailableFailure({super.code, this.retryAfter}) : super(status: 503);
  final Duration? retryAfter;
  @override
  bool get isTransient => true;
}

final class ServerFailure extends ApiFailure {
  const ServerFailure({super.status, super.code});
}

final class UnexpectedFailure extends ApiFailure {
  const UnexpectedFailure({super.status, super.code});
}
