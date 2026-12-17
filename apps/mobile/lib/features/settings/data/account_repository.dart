import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_providers.dart';
import '../../../core/api/generated/delivery_api.dart';
import '../../../core/network/api_failure.dart';
import '../../auth/data/federated_sign_in.dart';

final accountRepositoryProvider = Provider<AccountRepository>(
  (ref) => AccountRepository(ref.watch(deliveryApiProvider), ref.watch(federatedSignInProvider)),
);

/// Conta, aparelhos, métodos de acesso, exportação e exclusão (`/api/v1/account`, ciclo 3.1.4). Erros saem como
/// [ApiFailure]. Operações sensíveis respondem 403 `REAUTHENTICATION_REQUIRED` quando a última confirmação de
/// identidade passou de 5 minutos: a tela pede a senha (ou o provedor) e repete ([withRecentAuthentication]).
class AccountRepository {
  AccountRepository(this._api, this._federated);

  final DeliveryApi _api;
  final FederatedSignIn _federated;

  static const deletionConfirmation = 'EXCLUIR';

  Future<AccountSummary> summary() => _guard(() => _api.account.accountAccount());

  Future<ProfileResponse> profile() => _guard(() => _api.profile.profileGet());

  /// `PUT /me` substitui o perfil inteiro com controle de versão: parte do perfil atual e troca só o necessário.
  Future<ProfileResponse> updateProfile(ProfileResponse current, {String? displayName, ProfileRequestNavApp? navApp}) =>
      _guard(
        () => _api.profile.profileReplace(
          body: ProfileRequest(
            displayName: displayName ?? current.displayName,
            baseCity: current.baseCity,
            platforms: current.platforms?.map((p) => ProfileRequestPlatformsItem.fromJson(p.toJson())).toList(),
            navApp: navApp ?? (current.navApp == null ? null : ProfileRequestNavApp.fromJson(current.navApp!.toJson())),
            locale: current.locale,
            theme: current.theme == null ? null : ProfileRequestTheme.fromJson(current.theme!.toJson()),
            defaultServiceTimeS: current.defaultServiceTimeS,
            version: current.version,
          ),
        ),
      );

  Future<List<SessionView>> sessions() => _guard(() => _api.account.accountSessions());

  Future<void> revokeSession(String id) => _guard(() => _api.account.accountRevokeSession(sessionId: id));

  Future<int> revokeOtherSessions() => _guard(() async => (await _api.account.accountRevokeOthers()).revoked ?? 0);

  /// Encerra todas as sessões, inclusive esta (o servidor derruba os access tokens na hora).
  Future<void> revokeAllSessions() => _guard(() => _api.auth.authLogoutAll());

  Future<SignInMethods> signInMethods() => _guard(() => _api.account.accountSignInMethods());

  Future<void> reauthenticate(String password) =>
      _guard(() => _api.account.accountReauthenticate(body: ReauthenticateRequest(password: password)));

  /// Confirma a identidade com um token novo do provedor vinculado. `false` se o usuário cancelou no provedor.
  Future<bool> reauthenticateWith(FederatedProvider provider) => _guard(() async {
    final token = await _providerToken(provider);
    if (token == null) {
      return false;
    }
    await _api.account.accountReauthenticateFederated(provider: provider.name, body: token);
    return true;
  });

  Future<void> changePassword(String current, String next) => _guard(
    () => _api.account.accountChangePassword(
      body: ChangePasswordRequest(currentPassword: current, newPassword: next),
    ),
  );

  /// Vincula o provedor à conta logada (posse comprovada pela sessão + token novo; nunca por e-mail igual).
  /// `false` se o usuário cancelou no provedor.
  Future<bool> link(FederatedProvider provider) => _guard(() async {
    final token = await _providerToken(provider);
    if (token == null) {
      return false;
    }
    await _api.account.accountLink(provider: provider.name, body: token);
    return true;
  });

  /// Desvincula. Na Apple pede o código de autorização (se o usuário aceitar) para o servidor revogar o acesso lá.
  Future<AppleRevocationOutcome> unlink(FederatedProvider provider) => _guard(() async {
    final code = provider == FederatedProvider.apple ? await _appleAuthorizationCode() : null;
    final response = await _api.account.accountUnlink(
      provider: provider.name,
      body: UnlinkRequest(appleAuthorizationCode: code),
    );
    return AppleRevocationOutcome.fromJson(response.appleRevocation?.toJson());
  });

  /// Cópia dos dados do titular em JSON (texto formatado). O servidor não guarda arquivo; o app também não.
  Future<String> exportData() => _guard(() async {
    final data = await _api.account.accountExport();
    return const JsonEncoder.withIndent('  ').convert(data);
  });

  Future<DeletionResponse> requestDeletion({String? appleAuthorizationCode}) => _guard(
    () => _api.account.accountRequestDeletion(
      body: DeletionRequest(confirmation: deletionConfirmation, appleAuthorizationCode: appleAuthorizationCode),
    ),
  );

  /// Código de uso único da Apple para revogação (TN3194). Sem Apple disponível no aparelho, ou se o usuário cancelar,
  /// segue sem ele: a exclusão nunca é bloqueada por isso.
  Future<String?> appleAuthorizationCodeIfPossible() => _appleAuthorizationCode();

  Future<String?> _appleAuthorizationCode() async {
    if (!_federated.isAvailable(FederatedProvider.apple)) {
      return null;
    }
    try {
      final nonce = (await _api.auth.authFederatedNonce()).nonce;
      return nonce == null ? null : (await _federated.apple(nonce))?.authorizationCode;
    } on Object {
      return null;
    }
  }

  Future<ProviderTokenRequest?> _providerToken(FederatedProvider provider) async {
    switch (provider) {
      case FederatedProvider.google:
        final idToken = await _federated.google();
        return idToken == null ? null : ProviderTokenRequest(idToken: idToken);
      case FederatedProvider.apple:
        final nonce = (await _api.auth.authFederatedNonce()).nonce;
        if (nonce == null) {
          throw const UnexpectedFailure();
        }
        final apple = await _federated.apple(nonce);
        return apple == null ? null : ProviderTokenRequest(idToken: apple.idToken, nonce: nonce);
    }
  }

  static Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on DioException catch (e) {
      throw ApiFailure.from(e);
    }
  }
}

/// Resultado da revogação do acesso na Apple ao desvincular ou excluir.
enum AppleRevocationOutcome {
  notApplicable,
  revoked,

  /// Credenciais da Apple ainda não configuradas no servidor (ADR-0009): o usuário revoga em Ajustes do iPhone.
  notConfigured,
  failed;

  static AppleRevocationOutcome fromJson(Object? value) => switch (value) {
    'REVOKED' => revoked,
    'NOT_CONFIGURED' => notConfigured,
    'FAILED' => failed,
    _ => notApplicable,
  };

  bool get needsManualRevocation => this == notConfigured || this == failed;
}

bool isReauthenticationRequired(Object error) => error is ForbiddenFailure && error.code == 'REAUTHENTICATION_REQUIRED';
