import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/routes.dart';
import '../../../core/design/design.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/session/app_session.dart';
import '../../../core/session/token_store.dart';
import '../../../l10n/app_localizations.dart';
import '../data/auth_repository.dart';
import '../data/federated_sign_in.dart';
import '../domain/credential_rules.dart';
import 'auth_layout.dart';

/// Entrada de quem não tem sessão: e-mail e senha, e Apple/Google quando configurados. Sem tela intermediária.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _passwordFocus = FocusNode();
  String? _emailError;
  String? _passwordError;
  String? _formError;

  /// Ação em andamento (null = nenhuma). Bloqueia novo envio até terminar.
  Object? _busy;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _run(Object action, Future<SessionTokens?> Function() obtain) async {
    if (_busy != null) {
      return;
    }
    setState(() {
      _busy = action;
      _formError = null;
    });
    try {
      final tokens = await obtain();
      if (tokens == null) {
        return; // cancelado pelo usuário no provedor
      }
      await ref.read(appSessionProvider.notifier).signedIn(tokens);
      TextInput.finishAutofillContext(); // oferece salvar a senha no gerenciador
    } on ApiFailure catch (failure) {
      if (mounted) {
        setState(() => _formError = _message(action, failure));
      }
    } on SessionPersistenceException {
      if (mounted) {
        setState(() => _formError = AppLocalizations.of(context).authSessionSaveFailed);
      }
    } on Exception {
      if (mounted) {
        setState(() => _formError = _message(action, const UnexpectedFailure()));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = null);
      }
    }
  }

  String _message(Object action, ApiFailure failure) {
    final l10n = AppLocalizations.of(context);
    if (action is FederatedProvider) {
      final name = action == FederatedProvider.google ? 'Google' : 'Apple';
      return switch (failure) {
        ConflictFailure(code: 'FEDERATED_ACCOUNT_EXISTS') => l10n.authFederatedAccountExists,
        ValidationFailure(code: 'FEDERATED_EMAIL_REQUIRED') => l10n.authFederatedEmailRequired(name),
        UnavailableFailure(code: 'FEDERATED_PROVIDER_UNAVAILABLE') => l10n.authFederatedUnavailable(name),
        NetworkFailure() || TimeoutFailure() || RateLimitedFailure() => authFailureMessage(l10n, failure),
        _ => l10n.authFederatedFailed(name),
      };
    }
    return authFailureMessage(l10n, failure);
  }

  void _submit() {
    final l10n = AppLocalizations.of(context);
    final emailOk = CredentialRules.isEmail(_email.text);
    final passwordOk = _password.text.isNotEmpty;
    setState(() {
      _emailError = emailOk ? null : l10n.authEmailInvalid;
      _passwordError = passwordOk ? null : l10n.authPasswordRequired;
    });
    if (emailOk && passwordOk) {
      _run('password', () => ref.read(authRepositoryProvider).login(_email.text, _password.text));
    }
  }

  Future<SessionTokens?> _google() async {
    final idToken = await ref.read(federatedSignInProvider).google();
    return idToken == null ? null : ref.read(authRepositoryProvider).loginWithGoogle(idToken);
  }

  Future<SessionTokens?> _apple() async {
    final repository = ref.read(authRepositoryProvider);
    final nonce = await repository.federatedNonce();
    final apple = await ref.read(federatedSignInProvider).apple(nonce);
    return apple == null ? null : repository.loginWithApple(apple.idToken, nonce);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final expired = ref.watch(appSessionProvider) == SessionStatus.expired;
    final logoutUnverified = ref.watch(logoutNoticeProvider) == LogoutCleanup.unverified;
    final closure = ref.watch(accountClosureNoticeProvider);
    final federated = ref.watch(federatedSignInProvider);
    final apple = federated.isAvailable(FederatedProvider.apple);
    final google = federated.isAvailable(FederatedProvider.google);
    final busy = _busy != null;

    return AuthLayout(
      children: [
        if (expired) ...[TdInlineMessage.warning(l10n.authSessionExpired), const SizedBox(height: TdSpace.lg)],
        if (closure != null) ...[
          closure.closure == AccountClosure.deleted
              ? TdInlineMessage.success(l10n.deleteDone)
              : TdInlineMessage.info(l10n.deletePending),
          if (closure.appleManualRevocation) ...[
            const SizedBox(height: TdSpace.md),
            TdInlineMessage.info(l10n.appleManualRevocation),
          ],
          const SizedBox(height: TdSpace.lg),
        ],
        if (logoutUnverified) ...[
          TdInlineMessage.warning(l10n.authLogoutCleanupUnverified),
          const SizedBox(height: TdSpace.lg),
        ],
        const Align(alignment: Alignment.centerLeft, child: TdBrandMark(size: 56)),
        const SizedBox(height: TdSpace.xl),
        AuthTitle(l10n.authLoginTitle),
        AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TdTextField(
                label: l10n.authEmailLabel,
                controller: _email,
                errorText: _emailError,
                enabled: !busy,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.email, AutofillHints.username],
                onSubmitted: (_) => _passwordFocus.requestFocus(),
              ),
              const SizedBox(height: TdSpace.md),
              TdPasswordField(
                label: l10n.authPasswordLabel,
                controller: _password,
                focusNode: _passwordFocus,
                errorText: _passwordError,
                enabled: !busy,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
              ),
            ],
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TdTextButton(
            label: l10n.authForgotPassword,
            onPressed: busy ? null : () => context.push(AppRoutes.forgotPassword),
          ),
        ),
        if (_formError != null) ...[TdInlineMessage.error(_formError!), const SizedBox(height: TdSpace.md)],
        const SizedBox(height: TdSpace.sm),
        TdPrimaryButton(label: l10n.authLoginAction, loading: _busy == 'password', onPressed: busy ? null : _submit),
        if (apple || google) ...[
          const SizedBox(height: TdSpace.lg),
          _OrDivider(label: l10n.authOr),
          const SizedBox(height: TdSpace.lg),
          if (apple) ...[
            TdSecondaryButton(
              label: l10n.authContinueWithApple,
              icon: Icons.apple,
              loading: _busy == FederatedProvider.apple,
              onPressed: busy ? null : () => _run(FederatedProvider.apple, _apple),
            ),
            const SizedBox(height: TdSpace.md),
          ],
          if (google)
            TdSecondaryButton(
              label: l10n.authContinueWithGoogle,
              loading: _busy == FederatedProvider.google,
              onPressed: busy ? null : () => _run(FederatedProvider.google, _google),
            ),
        ],
        const SizedBox(height: TdSpace.xl),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(l10n.authNoAccount),
            TdTextButton(
              label: l10n.authCreateAccount,
              onPressed: busy ? null : () => context.push(AppRoutes.register),
            ),
          ],
        ),
      ],
    );
  }
}

class _OrDivider extends StatelessWidget {
  const _OrDivider({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = TdTheme.of(context).colors;
    return Row(
      children: [
        const Expanded(child: Divider()),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: TdSpace.md),
          child: Text(label, style: TextStyle(color: colors.textSecondary)),
        ),
        const Expanded(child: Divider()),
      ],
    );
  }
}
