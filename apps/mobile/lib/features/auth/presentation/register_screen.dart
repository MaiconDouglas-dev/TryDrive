import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/routes.dart';
import '../../../core/design/design.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/session/app_session.dart';
import '../../../l10n/app_localizations.dart';
import '../data/auth_repository.dart';
import '../domain/credential_rules.dart';
import 'auth_layout.dart';

/// Cadastro só com e-mail e senha. Depois de criada, a conta entra sozinha com as credenciais que o usuário acabou
/// de digitar (decisão em MOBILE_IMPLEMENTATION_PLAN.md); se esse login falhar, volta para "Entrar" com aviso.
class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  final _passwordFocus = FocusNode();
  final _confirmFocus = FocusNode();
  String? _emailError;
  String? _passwordError;
  String? _confirmError;
  String? _formError;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_email, _password, _confirm]) {
      c.dispose();
    }
    _passwordFocus.dispose();
    _confirmFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) {
      return;
    }
    final l10n = AppLocalizations.of(context);
    final emailOk = CredentialRules.isEmail(_email.text);
    final problem = CredentialRules.checkNewPassword(_password.text, email: _email.text);
    final matches = _password.text == _confirm.text;
    setState(() {
      _emailError = emailOk ? null : l10n.authEmailInvalid;
      _passwordError = problem == null ? null : passwordProblemMessage(l10n, problem);
      _confirmError = matches ? null : l10n.authPasswordMismatch;
      _formError = null;
    });
    if (!emailOk || problem != null || !matches) {
      return;
    }
    setState(() => _busy = true);
    final repository = ref.read(authRepositoryProvider);
    try {
      await repository.register(_email.text, _password.text);
    } on ApiFailure catch (failure) {
      if (mounted) {
        setState(() {
          _busy = false;
          if (failure case ValidationFailure(code: 'WEAK_PASSWORD')) {
            _passwordError = authFailureMessage(l10n, failure);
          } else {
            _formError = authFailureMessage(l10n, failure);
          }
        });
      }
      return;
    }
    try {
      final tokens = await repository.login(_email.text, _password.text);
      await ref.read(appSessionProvider.notifier).signedIn(tokens);
      TextInput.finishAutofillContext();
    } on Exception {
      // Conta criada, mas a entrada automática falhou: segue para "Entrar" com o aviso.
      if (mounted) {
        final messenger = ScaffoldMessenger.of(context);
        context.go(AppRoutes.login);
        messenger.showSnackBar(SnackBar(content: Text(l10n.authAccountCreated)));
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
        AuthTitle(l10n.authRegisterTitle, subtitle: l10n.authRegisterSubtitle),
        AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TdTextField(
                label: l10n.authEmailLabel,
                controller: _email,
                errorText: _emailError,
                enabled: !_busy,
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
        TdPrimaryButton(label: l10n.authRegisterAction, loading: _busy, onPressed: _busy ? null : _submit),
        const SizedBox(height: TdSpace.md),
        TdTextButton(label: l10n.authHaveAccount, onPressed: _busy ? null : () => context.go(AppRoutes.login)),
      ],
    );
  }
}
