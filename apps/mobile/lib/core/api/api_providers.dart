import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import '../logging/app_logger.dart';
import '../network/logging_interceptor.dart';
import '../network/retry_interceptor.dart';
import '../session/auth_interceptor.dart';
import '../session/token_store.dart';
import 'generated/delivery_api.dart';

/// Sobrescrito em `bootstrap` com a configuração validada do ambiente.
final appConfigProvider = Provider<AppConfig>((ref) => throw UnimplementedError('appConfigProvider'));

final appLoggerProvider = Provider<AppLogger>((ref) => const AppLogger(enabled: !kReleaseMode));

final tokenStoreProvider = Provider<TokenStore>((ref) => SecureTokenStore());

/// Incrementa quando a sessão expira (refresh rejeitado); a navegação de auth (ciclo 3.1.2) escuta isto.
final sessionExpiredProvider = NotifierProvider<SessionExpiredNotifier, int>(SessionExpiredNotifier.new);

class SessionExpiredNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void expired() => state++;
}

BaseOptions _baseOptions(AppConfig config) => BaseOptions(
  baseUrl: config.apiBaseUrl.toString(),
  connectTimeout: config.connectTimeout,
  receiveTimeout: config.receiveTimeout,
  sendTimeout: config.sendTimeout,
);

/// Dio da API: log seguro → sessão Bearer → repetição limitada.
final dioProvider = Provider<Dio>((ref) {
  final config = ref.watch(appConfigProvider);
  final logger = ref.watch(appLoggerProvider);
  final dio = Dio(_baseOptions(config));
  // Cliente sem interceptor de sessão, só para o refresh (evita recursão de 401).
  final refreshApi = DeliveryApi(Dio(_baseOptions(config))..interceptors.add(LoggingInterceptor(logger)));
  dio.interceptors.addAll([
    LoggingInterceptor(logger),
    AuthInterceptor(
      store: ref.watch(tokenStoreProvider),
      retryClient: dio,
      refresh: (refreshToken) => refreshTokens(refreshApi, refreshToken),
      onSessionExpired: () => ref.read(sessionExpiredProvider.notifier).expired(),
    ),
    RetryInterceptor(client: dio),
  ]);
  ref.onDispose(dio.close);
  return dio;
});

final deliveryApiProvider = Provider<DeliveryApi>((ref) => DeliveryApi(ref.watch(dioProvider)));

/// Chamada de refresh pelo cliente gerado. Resposta sem os dois tokens é tratada como refresh rejeitado.
Future<SessionTokens> refreshTokens(DeliveryApi api, String refreshToken) async {
  final response = await api.auth.authRefresh(body: RefreshRequest(refreshToken: refreshToken));
  final access = response.accessToken;
  final refresh = response.refreshToken;
  if (access == null || refresh == null) {
    throw DioException.badResponse(
      statusCode: 401,
      requestOptions: RequestOptions(path: '/api/v1/auth/refresh'),
      response: Response<void>(requestOptions: RequestOptions(path: '/api/v1/auth/refresh'), statusCode: 401),
    );
  }
  return SessionTokens(accessToken: access, refreshToken: refresh);
}
