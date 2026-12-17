import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/routes.dart';
import '../../../core/api/api_providers.dart';
import '../../../core/config/app_config.dart';
import '../../../core/design/design.dart';
import '../../../core/network/api_failure.dart';
import '../../../l10n/app_localizations.dart';
import '../data/auth_repository.dart';
import '../domain/credential_rules.dart';
import 'auth_layout.dart';

/// Pedido do link de redefinição. A resposta é a mesma exista ou não a conta (o servidor também não diferencia).
class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  ConsumerState<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _email = TextEditingController();
  String? _emailError;
  String? _formError;
  bool _busy = false;
  bool _sent = false;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) {
      return;
    }
    final l10n = AppLocalizations.of(context);
    final ok = CredentialRules.isEmail(_email.text);
    setState(() {
      _emailError = ok ? null : l10n.authEmailInvalid;
      _formError = null;
    });
    if (!ok) {
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(authRepositoryProvider).requestPasswordReset(_email.text);
      if (mounted) {
        setState(() => _sent = true);
      }
    } on ApiFailure catch (failure) {
      if (mounted) {
        setState(
          () => _formError = failure is UnavailableFailure && failure.code == 'PASSWORD_RESET_UNAVAILABLE'
              ? l10n.authForgotUnavailable
              : authFailureMessage(l10n, failure),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AuthLayout(
      showBack: true,
      children: [
        AuthTitle(l10n.authForgotTitle, subtitle: _sent ? null : l10n.authForgotBody),
        if (_sent) ...[
          TdInlineMessage.success(l10n.authForgotSent),
          // O adaptador de desenvolvimento grava a mensagem num arquivo local: a tela não finge envio real.
          if (ref.watch(appConfigProvider).environment == AppEnvironment.dev) ...[
            const SizedBox(height: TdSpace.md),
            TdInlineMessage.info(l10n.authForgotDevOutbox),
          ],
          const SizedBox(height: TdSpace.xl),
          TdPrimaryButton(label: l10n.authHaveCode, onPressed: () => context.push(AppRoutes.resetPassword)),
          const SizedBox(height: TdSpace.md),
          TdTextButton(label: l10n.authBackToLogin, onPressed: () => context.go(AppRoutes.login)),
        ] else ...[
          TdTextField(
            label: l10n.authEmailLabel,
            controller: _email,
            errorText: _emailError,
            enabled: !_busy,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.send,
            autofillHints: const [AutofillHints.email],
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: TdSpace.lg),
          if (_formError != null) ...[TdInlineMessage.error(_formError!), const SizedBox(height: TdSpace.md)],
          TdPrimaryButton(label: l10n.authForgotAction, loading: _busy, onPressed: _busy ? null : _submit),
          const SizedBox(height: TdSpace.md),
          TdTextButton(label: l10n.authHaveCode, onPressed: _busy ? null : () => context.push(AppRoutes.resetPassword)),
        ],
      ],
    );
  }
}
