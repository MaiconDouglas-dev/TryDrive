import 'package:material_ui/material_ui.dart';

import '../../../core/design/design.dart';
import '../../../core/network/api_failure.dart';
import '../../../l10n/app_localizations.dart';
import '../../diagnostics/failure_messages.dart';
import '../domain/credential_rules.dart';

/// Moldura das telas de conta: rolável (teclado aberto, texto ampliado), largura de leitura limitada em telas largas,
/// título grande no topo, conteúdo em coluna. Sem cards nem gradientes (DESIGN_SYSTEM.md).
class AuthLayout extends StatelessWidget {
  const AuthLayout({required this.children, this.showBack = false, super.key});

  final List<Widget> children;
  final bool showBack;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: showBack ? AppBar() : null,
    body: SafeArea(
      top: !showBack,
      child: Center(
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.all(TdSpace.screen),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
          ),
        ),
      ),
    ),
  );
}

class AuthTitle extends StatelessWidget {
  const AuthTitle(this.title, {this.subtitle, super.key});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = TdTheme.of(context).colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(header: true, child: Text(title, style: text.headlineLarge)),
        if (subtitle != null) ...[
          const SizedBox(height: TdSpace.sm),
          Text(subtitle!, style: text.bodyLarge?.copyWith(color: colors.textSecondary)),
        ],
        const SizedBox(height: TdSpace.xl),
      ],
    );
  }
}

/// Texto da regra de senha que falhou.
String passwordProblemMessage(AppLocalizations l10n, PasswordProblem problem) => switch (problem) {
  PasswordProblem.tooShort => l10n.authPasswordTooShort,
  PasswordProblem.tooLong => l10n.authPasswordTooLong,
  PasswordProblem.tooCommon => l10n.authPasswordTooCommon,
  PasswordProblem.sameAsEmail => l10n.authPasswordSameAsEmail,
};

/// Mensagem segura para falhas comuns das telas de conta (nunca o `detail` do servidor).
String authFailureMessage(AppLocalizations l10n, ApiFailure failure) => switch (failure) {
  UnauthorizedFailure(code: 'INVALID_CREDENTIALS') => l10n.authInvalidCredentials,
  ConflictFailure(code: 'EMAIL_UNAVAILABLE') => l10n.authEmailUnavailable,
  ValidationFailure(code: 'WEAK_PASSWORD', :final reason) => passwordProblemMessage(
    l10n,
    CredentialRules.fromServerReason(reason) ?? PasswordProblem.tooShort,
  ),
  ValidationFailure(code: 'RESET_TOKEN_EXPIRED') => l10n.authResetExpired,
  ValidationFailure(code: 'RESET_TOKEN_INVALID') => l10n.authResetInvalid,
  ValidationFailure() => l10n.authEmailInvalid,
  _ => failureMessage(l10n, failure),
};
