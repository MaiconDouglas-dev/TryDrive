import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/routes.dart';
import '../../../core/design/design.dart';
import '../../../core/network/api_failure.dart';
import '../../../l10n/app_localizations.dart';
import '../data/auth_repository.dart';
import '../domain/credential_rules.dart';
import 'auth_layout.dart';

/// Nova senha com o código do e-mail. O código pode vir no link (`/reset-password?token=`) ou ser colado.
/// Link vencido ou já usado leva a pedir outro; a redefinição encerra as sessões em todos os aparelhos.
class ResetPasswordScreen extends ConsumerStatefulWidget {
  const ResetPasswordScreen({this.token, super.key});

  final String? token;

  @override
  ConsumerState<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends ConsumerState<ResetPasswordScreen> {
  late final _code = TextEditingController(text: widget.token ?? '');
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  final _confirmFocus = FocusNode();
  String? _codeError;
  String? _passwordError;
  String? _confirmError;
  String? _formError;
  bool _linkDead = false;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_code, _password, _confirm]) {
      c.dispose();
    }
    _confirmFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) {
      return;
    }
    final l10n = AppLocalizations.of(context);
    final codeOk = CredentialRules.isResetToken(_code.text);
    final problem = CredentialRules.checkNewPassword(_password.text);
    final matches = _password.text == _confirm.text;
    setState(() {
      _codeError = codeOk ? null : l10n.authResetCodeInvalid;
      _passwordError = problem == null ? null : passwordProblemMessage(l10n, problem);
      _confirmError = matches ? null : l10n.authPasswordMismatch;
      _formError = null;
      _linkDead = false;
    });
    if (!codeOk || problem != null || !matches) {
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(authRepositoryProvider).resetPassword(_code.text, _password.text);
      if (mounted) {
        final messenger = ScaffoldMessenger.of(context);
        context.go(AppRoutes.login);
        messenger.showSnackBar(SnackBar(content: Text(l10n.authResetDone)));
      }
    } on ApiFailure catch (failure) {
      if (mounted) {
        setState(() {
          if (failure case ValidationFailure(code: 'WEAK_PASSWORD')) {
            _passwordError = authFailureMessage(l10n, failure);
          } else {
            _formError = authFailureMessage(l10n, failure);
            _linkDead =
                failure is ValidationFailure &&
                (failure.code == 'RESET_TOKEN_EXPIRED' || failure.code == 'RESET_TOKEN_INVALID');
          }
        });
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
        AuthTitle(l10n.authResetTitle, subtitle: l10n.authResetBody),
        TdTextField(
          label: l10n.authResetCodeLabel,
          controller: _code,
          errorText: _codeError,
          enabled: !_busy,
          keyboardType: TextInputType.visiblePassword,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.oneTimeCode],
        ),
        const SizedBox(height: TdSpace.md),
        AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TdPasswordField(
                label: l10n.authResetNewPassword,
                controller: _password,
                helperText: l10n.authPasswordHint,
                errorText: _passwordError,
                enabled: !_busy,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.newPassword],
                onSubmitted: (_) => _confirmFocus.requestFocus(),
              ),
              const SizedBox(height: TdSpace.md),
              TdPasswordField(
                label: l10n.authConfirmPasswordLabel,
                controller: _confirm,
                focusNode: _confirmFocus,
                errorText: _confirmError,
                enabled: !_busy,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.newPassword],
                onSubmitted: (_) => _submit(),
              ),
            ],
          ),
        ),
        const SizedBox(height: TdSpace.lg),
        if (_formError != null) ...[TdInlineMessage.error(_formError!), const SizedBox(height: TdSpace.md)],
        if (_linkDead) ...[
          TdSecondaryButton(
            label: l10n.authRequestNewLink,
            onPressed: () => context.pushReplacement(AppRoutes.forgotPassword),
          ),
          const SizedBox(height: TdSpace.md),
        ],
        TdPrimaryButton(label: l10n.authResetAction, loading: _busy, onPressed: _busy ? null : _submit),
      ],
    );
  }
}
