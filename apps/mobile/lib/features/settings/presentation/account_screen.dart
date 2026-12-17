import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/routes.dart';
import '../../../core/api/generated/delivery_api.dart';
import '../../../core/design/design.dart';
import '../../../core/network/api_failure.dart';
import '../../../l10n/app_localizations.dart';
import '../../account/data/account_providers.dart';
import '../../auth/domain/credential_rules.dart';
import '../../auth/presentation/auth_layout.dart' show passwordProblemMessage;
import '../../diagnostics/failure_messages.dart';
import '../data/account_providers.dart';
import '../data/account_repository.dart';
import 'settings_page.dart';

/// Minha conta (M5): e-mail (só leitura: troca exige confirmação do endereço novo, fora do ciclo), nome de exibição
/// editável, plano, data de criação e troca de senha. Nada de CPF, RG ou telefone.
class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  Future<void> _editName(BuildContext context, WidgetRef ref, ProfileResponse profile) async {
    final saved = await showTdBottomSheet<bool>(context, builder: (_) => _DisplayNameSheet(profile: profile));
    if (saved == true && context.mounted) {
      showSettingsMessage(context, AppLocalizations.of(context).accountSaved);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final summary = ref.watch(accountSummaryProvider);
    final profile = ref.watch(profileProvider);
    final plan = ref.watch(currentPlanProvider).value;
    final dates = MaterialLocalizations.of(context);
    return SettingsPage(
      title: l10n.settingsMyAccount,
      children: [
        AsyncSection(
          value: summary,
          onRetry: () => ref.invalidate(accountSummaryProvider),
          builder: (account) => Column(
            children: [
              TdGroupedSection(
                footer: l10n.accountEmailFooter,
                children: [
                  TdSettingsTile(icon: Icons.mail_outline, title: l10n.accountEmail, subtitle: account.email),
                  TdSettingsTile(
                    icon: Icons.badge_outlined,
                    title: l10n.accountDisplayName,
                    value: switch (profile.value?.displayName) {
                      final String name when name.isNotEmpty => name,
                      _ => profile.hasValue ? l10n.accountDisplayNameEmpty : null,
                    },
                    onTap: profile.value == null ? null : () => _editName(context, ref, profile.value!),
                  ),
                  if (plan != null)
                    TdSettingsTile(icon: Icons.workspace_premium_outlined, title: l10n.homePlanLabel, value: plan),
                  if (account.createdAt != null)
                    TdSettingsTile(
                      icon: Icons.event_outlined,
                      title: l10n.accountMemberSince,
                      value: dates.formatShortDate(account.createdAt!.toLocal()),
                    ),
                ],
              ),
              if (account.hasPassword ?? false) ...[
                const SizedBox(height: TdSpace.xl),
                TdGroupedSection(
                  children: [
                    TdSettingsTile(
                      icon: Icons.password,
                      title: l10n.accountChangePassword,
                      onTap: () => context.push(AppRoutes.settingsChangePassword),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _DisplayNameSheet extends ConsumerStatefulWidget {
  const _DisplayNameSheet({required this.profile});

  final ProfileResponse profile;

  @override
  ConsumerState<_DisplayNameSheet> createState() => _DisplayNameSheetState();
}

class _DisplayNameSheetState extends ConsumerState<_DisplayNameSheet> {
  late final _name = TextEditingController(text: widget.profile.displayName ?? '');
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    final name = _name.text.trim();
    if (name.length > 80) {
      setState(() => _error = l10n.accountDisplayNameTooLong);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(accountRepositoryProvider).updateProfile(widget.profile, displayName: name);
      ref.invalidate(profileProvider);
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } on ApiFailure catch (e) {
      ref.invalidate(profileProvider);
      setState(() => _error = e is ConflictFailure ? l10n.accountConflict : failureMessage(l10n, e));
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.all(TdSpace.screen),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(header: true, child: Text(l10n.accountDisplayName, style: Theme.of(context).textTheme.titleLarge)),
          const SizedBox(height: TdSpace.lg),
          TdTextField(
            label: l10n.accountDisplayName,
            hint: l10n.accountDisplayNameHint,
            controller: _name,
            enabled: !_busy,
            errorText: _error,
            autofillHints: const [AutofillHints.name],
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: TdSpace.lg),
          TdPrimaryButton(label: l10n.commonSave, loading: _busy, onPressed: _save),
          TdTextButton(label: l10n.commonCancel, onPressed: _busy ? null : () => Navigator.of(context).pop(false)),
        ],
      ),
    );
  }
}

/// Troca de senha: pede a atual, aplica a mesma regra do cadastro e encerra as sessões dos outros aparelhos.
class ChangePasswordScreen extends ConsumerStatefulWidget {
  const ChangePasswordScreen({super.key});

  @override
  ConsumerState<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends ConsumerState<ChangePasswordScreen> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  String? _currentError;
  String? _nextError;
  String? _formError;
  bool _busy = false;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final l10n = AppLocalizations.of(context);
    final problem = CredentialRules.checkNewPassword(_next.text);
    setState(() {
      _currentError = _current.text.isEmpty ? l10n.authPasswordRequired : null;
      _nextError = problem == null ? null : passwordProblemMessage(l10n, problem);
      _formError = null;
    });
    if (_currentError != null || _nextError != null) {
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(accountRepositoryProvider).changePassword(_current.text, _next.text);
      ref.invalidate(sessionsProvider);
      if (mounted) {
        showSettingsMessage(context, l10n.passwordChanged);
        context.pop();
      }
    } on ApiFailure catch (e) {
      setState(() {
        switch (e) {
          case UnauthorizedFailure(code: 'INVALID_CREDENTIALS'):
            _currentError = l10n.passwordWrongCurrent;
          case ConflictFailure(code: 'PASSWORD_UNCHANGED'):
            _nextError = l10n.passwordUnchanged;
          case ValidationFailure(code: 'WEAK_PASSWORD', :final reason):
            _nextError = passwordProblemMessage(
              l10n,
              CredentialRules.fromServerReason(reason) ?? PasswordProblem.tooShort,
            );
          default:
            _formError = failureMessage(l10n, e);
        }
      });
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SettingsPage(
      title: l10n.accountChangePassword,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: TdSpace.xs),
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(l10n.passwordChangeBody),
                const SizedBox(height: TdSpace.xl),
                TdPasswordField(
                  label: l10n.passwordCurrent,
                  controller: _current,
                  enabled: !_busy,
                  errorText: _currentError,
                  textInputAction: TextInputAction.next,
                ),
                const SizedBox(height: TdSpace.lg),
                TdPasswordField(
                  label: l10n.passwordNew,
                  controller: _next,
                  enabled: !_busy,
                  errorText: _nextError,
                  helperText: l10n.authPasswordHint,
                  autofillHints: const [AutofillHints.newPassword],
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submit(),
                ),
                if (_formError != null) ...[const SizedBox(height: TdSpace.lg), TdInlineMessage.error(_formError!)],
                const SizedBox(height: TdSpace.xl),
                TdPrimaryButton(label: l10n.accountChangePassword, loading: _busy, onPressed: _submit),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
