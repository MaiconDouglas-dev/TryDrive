import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../../../core/api/api_providers.dart';
import '../../../core/config/app_config.dart';

enum FederatedProvider { google, apple }

/// Obtém o ID token do provedor no aparelho. O app nunca decide a identidade: o token vai para o backend, que valida
/// assinatura, emissor, audiência, validade e uso único (ADR-0009). Os SDKs só são carregados no toque do botão.
abstract interface class FederatedSignIn {
  bool isAvailable(FederatedProvider provider);

  /// ID token do Google, ou `null` se o usuário cancelou.
  Future<String?> google();

  /// Credencial da Apple com o SHA-256 de [rawNonce] embutido no ID token, ou `null` se o usuário cancelou.
  Future<AppleAuthorization?> apple(String rawNonce);
}

/// O que a Apple devolve no aparelho. O [authorizationCode] (uso único, vale 5 minutos) só é enviado ao servidor para
/// revogar o acesso na Apple ao desvincular ou excluir a conta (TN3194); o login usa só o [idToken].
class AppleAuthorization {
  const AppleAuthorization({required this.idToken, this.authorizationCode});

  final String idToken;
  final String? authorizationCode;
}

final federatedSignInProvider = Provider<FederatedSignIn>((ref) => PluginFederatedSignIn(ref.watch(appConfigProvider)));

class PluginFederatedSignIn implements FederatedSignIn {
  PluginFederatedSignIn(this._config);

  final AppConfig _config;
  Future<void>? _googleReady;

  @override
  bool isAvailable(FederatedProvider provider) => switch (provider) {
    FederatedProvider.google => _config.googleServerClientId != null,
    // Sign in with Apple no Android exige um fluxo web com Services ID e callback no servidor (não configurado).
    FederatedProvider.apple => _config.appleSignInEnabled && defaultTargetPlatform == TargetPlatform.iOS,
  };

  @override
  Future<String?> google() async {
    // initialize só pode ser chamado uma vez por execução (google_sign_in 7.x); por isso o nonce do servidor não
    // é usado no Google e a proteção contra replay é o uso único do token no backend (ADR-0009).
    await (_googleReady ??= GoogleSignIn.instance.initialize(serverClientId: _config.googleServerClientId));
    try {
      final account = await GoogleSignIn.instance.authenticate();
      return account.authentication.idToken;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled || e.code == GoogleSignInExceptionCode.interrupted) {
        return null;
      }
      rethrow;
    }
  }

  @override
  Future<AppleAuthorization?> apple(String rawNonce) async {
    try {
      final credential = await SignInWithApple.getAppleIDCredential(
        scopes: const [AppleIDAuthorizationScopes.email],
        nonce: sha256.convert(utf8.encode(rawNonce)).toString(),
      );
      final idToken = credential.identityToken;
      return idToken == null
          ? null
          : AppleAuthorization(idToken: idToken, authorizationCode: credential.authorizationCode);
    } on SignInWithAppleAuthorizationException catch (e) {
      if (e.code == AuthorizationErrorCode.canceled) {
        return null;
      }
      rethrow;
    }
  }
}
