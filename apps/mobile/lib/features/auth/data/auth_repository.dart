import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_providers.dart';
import '../../../core/api/generated/delivery_api.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/session/token_store.dart';
import '../domain/credential_rules.dart';

final authRepositoryProvider = Provider<AuthRepository>((ref) => AuthRepository(ref.watch(deliveryApiProvider)));

/// Chamadas públicas de autenticação pelo cliente gerado. Erros saem como [ApiFailure] (nunca o `detail` do servidor).
/// O rótulo do aparelho é só a plataforma ("android"/"ios"): o modelo do aparelho não é enviado (minimização).
class AuthRepository {
  AuthRepository(this._api);

  final DeliveryApi _api;

  static String get _deviceLabel => defaultTargetPlatform.name;

  /// Plataforma da sessão, para a lista de aparelhos em Ajustes → Segurança e sessões.
  static LoginRequestPlatform get _platform => switch (defaultTargetPlatform) {
    TargetPlatform.android => LoginRequestPlatform.android,
    TargetPlatform.iOS => LoginRequestPlatform.ios,
    _ => LoginRequestPlatform.other,
  };

  static FederatedLoginRequestPlatform get _federatedPlatform =>
      FederatedLoginRequestPlatform.fromJson(_platform.toJson());

  Future<SessionTokens> login(String email, String password) => _guard(
    () async => _tokens(
      await _api.auth.authLogin(
        body: LoginRequest(
          email: CredentialRules.normalizeEmail(email),
          password: password,
          deviceLabel: _deviceLabel,
          platform: _platform,
        ),
      ),
    ),
  );

  Future<void> register(String email, String password) => _guard(
    () => _api.auth.authRegister(
      body: RegisterRequest(email: CredentialRules.normalizeEmail(email), password: password),
    ),
  );

  Future<void> requestPasswordReset(String email) => _guard(
    () => _api.auth.authForgotPassword(body: ForgotPasswordRequest(email: CredentialRules.normalizeEmail(email))),
  );

  Future<void> resetPassword(String token, String newPassword) => _guard(
    () => _api.auth.authResetPassword(
      body: ResetPasswordRequest(token: token.trim(), newPassword: newPassword),
    ),
  );

  /// Nonce de uso único emitido pelo servidor (Apple recebe o SHA-256 dele).
  Future<String> federatedNonce() => _guard(() async {
    final nonce = (await _api.auth.authFederatedNonce()).nonce;
    if (nonce == null) {
      throw const UnexpectedFailure();
    }
    return nonce;
  });

  Future<SessionTokens> loginWithGoogle(String idToken) => _guard(
    () async => _tokens(
      await _api.auth.authFederatedGoogle(
        body: FederatedLoginRequest(idToken: idToken, deviceLabel: _deviceLabel, platform: _federatedPlatform),
      ),
    ),
  );

  Future<SessionTokens> loginWithApple(String idToken, String nonce) => _guard(
    () async => _tokens(
      await _api.auth.authFederatedApple(
        body: FederatedLoginRequest(
          idToken: idToken,
          nonce: nonce,
          deviceLabel: _deviceLabel,
          platform: _federatedPlatform,
        ),
      ),
    ),
  );

  static SessionTokens _tokens(TokenResponse response) {
    final access = response.accessToken;
    final refresh = response.refreshToken;
    if (access == null || refresh == null) {
      throw const UnexpectedFailure();
    }
    return SessionTokens(accessToken: access, refreshToken: refresh);
  }

  static Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on DioException catch (e) {
      throw ApiFailure.from(e);
    }
  }
}
