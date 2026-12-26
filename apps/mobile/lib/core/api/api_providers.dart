import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import '../logging/app_logger.dart';
import '../network/dev_certificate.dart';
import '../network/logging_interceptor.dart';
import '../network/retry_interceptor.dart';
import '../session/app_session.dart';
import '../session/auth_interceptor.dart';
import '../session/logout_marker.dart';
import '../session/token_store.dart';
import 'generated/delivery_api.dart';

/// Sobrescrito em `bootstrap` com a configuração validada do ambiente.
final appConfigProvider = Provider<AppConfig>((ref) => throw UnimplementedError('appConfigProvider'));

final appLoggerProvider = Provider<AppLogger>((ref) => const AppLogger(enabled: !kReleaseMode));

final tokenStoreProvider = Provider<TokenStore>((ref) => SecureTokenStore(null, PreferencesLogoutMarker()));

BaseOptions _baseOptions(AppConfig config) => BaseOptions(
  baseUrl: config.apiBaseUrl.toString(),
  connectTimeout: config.connectTimeout,
  receiveTimeout: config.receiveTimeout,
  sendTimeout: config.sendTimeout,
);

/// Cliente HTTP da API; a principal e a de renovação de sessão saem daqui, com a mesma confiança.
Dio _apiClient(AppConfig config) {
  final dio = Dio(_baseOptions(config));
  final certificate = config.devApiCertificate;
  if (certificate != null) {
    trustOnly(dio, certificate);
  }
  return dio;
}

/// Dio da API: log seguro → sessão Bearer → repetição limitada.
final dioProvider = Provider<Dio>((ref) {
  final config = ref.watch(appConfigProvider);
  final logger = ref.watch(appLoggerProvider);
  final dio = _apiClient(config);
  // Cliente sem interceptor de sessão, só para o refresh (evita recursão de 401).
  final refreshApi = DeliveryApi(_apiClient(config)..interceptors.add(LoggingInterceptor(logger)));
  final auth = AuthInterceptor(
    store: ref.watch(tokenStoreProvider),
    retryClient: dio,
    refresh: (refreshToken) => refreshTokens(refreshApi, refreshToken),
    onSessionExpired: () => ref.read(appSessionProvider.notifier).expired(),
  );
  dio.interceptors.addAll([LoggingInterceptor(logger), auth, RetryInterceptor(client: dio)]);
  ref.onDispose(() {
    auth.dispose();
    dio.close();
  });
  return dio;
});

/// Geração da sessão atual. Todo provider com dados do usuário deve dar `ref.watch` aqui: no logout ou na troca de
/// conta ele é refeito do zero (nada da conta anterior sobra em cache).
final sessionGenerationProvider = NotifierProvider<SessionGeneration, int>(SessionGeneration.new);

class SessionGeneration extends Notifier<int> {
  @override
  int build() {
    final store = ref.watch(tokenStoreProvider);
    void listener() => state = store.generation;
    store.addGenerationListener(listener);
    ref.onDispose(() => store.removeGenerationListener(listener));
    return store.generation;
  }
}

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
