import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_providers.dart';
import '../../core/network/api_failure.dart';
import '../../core/session/auth_interceptor.dart';

/// Resultado da verificação técnica do servidor (tela temporária do ciclo 3.1.1).
sealed class HealthResult {
  const HealthResult();
}

final class HealthUp extends HealthResult {
  const HealthUp();
}

final class HealthDown extends HealthResult {
  const HealthDown();
}

final class HealthFailed extends HealthResult {
  const HealthFailed(this.failure);
  final ApiFailure failure;
}

/// Consulta `/actuator/health`, que o backend já expõe sem token e sem detalhes. Nenhum endpoint foi aberto para isso.
class BackendHealth {
  BackendHealth(this._dio);

  final Dio _dio;

  Future<HealthResult> check() async {
    try {
      final response = await _dio.get<Object?>(
        '/actuator/health',
        options: Options(extra: {AuthInterceptor.skipAuth: true}),
      );
      final body = response.data;
      return body is Map && body['status'] == 'UP' ? const HealthUp() : const HealthDown();
    } on DioException catch (e) {
      final failure = ApiFailure.from(e);
      return failure.status == 503 ? const HealthDown() : HealthFailed(failure);
    }
  }
}

final backendHealthProvider = Provider<BackendHealth>((ref) => BackendHealth(ref.watch(dioProvider)));
