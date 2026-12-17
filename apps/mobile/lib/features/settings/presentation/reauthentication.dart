import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/design/design.dart';
import '../../../core/network/api_failure.dart';
import '../../../l10n/app_localizations.dart';
import '../../auth/data/federated_sign_in.dart';
import '../../diagnostics/failure_messages.dart';
import '../data/account_providers.dart';
import '../data/account_repository.dart';

/// Executa [action]; se o servidor pedir confirmação recente de identidade (403 `REAUTHENTICATION_REQUIRED`), pede a
/// senha ou o provedor vinculado e repete uma vez. Devolve `null` se o usuário desistiu da confirmação.
Future<T?> withRecentAuthentication<T>(BuildContext context, Future<T> Function() action) async {
  try {
    return await action();
  } on ApiFailure catch (e) {
    if (!isReauthenticationRequired(e) || !context.mounted) {
      rethrow;
    }
    final confirmed = await showTdBottomSheet<bool>(context, builder: (_) => const ReauthenticationSheet());
    if (confirmed != true) {
      return null;
    }
    return action();
  }
}

String providerLabel(FederatedProvider provider) => switch (provider) {
  FederatedProvider.google => 'Google',
  FederatedProvider.apple => 'Apple',
};

/// Painel de confirmação de identidade: senha (quando a conta tem) ou um provedor vinculado e disponível no aparelho.
class ReauthenticationSheet extends ConsumerStatefulWidget {
  const ReauthenticationSheet({super.key});

  @override
  ConsumerState<ReauthenticationSheet> createState() => _ReauthenticationSheetState();
}

class _ReauthenticationSheetState extends ConsumerState<ReauthenticationSheet> {
  final _password = TextEditingController();
  String? _error;
  Object? _busy;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _run(Object key, Future<bool> Function() confirm) async {
    final l10n = AppLocalizations.of(context);
    setState(() {
      _busy = key;
      _error = null;
    });
    try {
      if (await confirm() && mounted) {
        Navigator.of(context).pop(true);
      }
    } on ApiFailure catch (e) {
      setState(
        () => _error = switch (e) {
          UnauthorizedFailure(code: 'INVALID_CREDENTIALS') => l10n.passwordWrongCurrent,
          _ => failureMessage(l10n, e),
        },
      );
    } finally {
      if (mounted) {
        setState(() => _busy = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final repository = ref.watch(accountRepositoryProvider);
    final federated = ref.watch(federatedSignInProvider);
    final methods = ref.watch(signInMethodsProvider);
    final busy = _busy != null;
    return Padding(
      padding: const EdgeInsets.all(TdSpace.screen),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(header: true, child: Text(l10n.reauthTitle, style: Theme.of(context).textTheme.titleLarge)),
          const SizedBox(height: TdSpace.xs),
          Text(l10n.reauthBody),
          const SizedBox(height: TdSpace.lg),
          ...switch (methods) {
            AsyncData(:final value) => [
              if (value.password ?? false) ...[
                TdPasswordField(
                  label: l10n.authPasswordLabel,
                  controller: _password,
                  enabled: !busy,
                  errorText: _error,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.password],
                  onSubmitted: (_) => _confirmPassword(repository),
                ),
                const SizedBox(height: TdSpace.lg),
                TdPrimaryButton(
                  label: l10n.reauthConfirm,
                  loading: _busy == 'password',
                  onPressed: busy ? null : () => _confirmPassword(repository),
                ),
              ] else if (_error != null) ...[
                TdInlineMessage.error(_error!),
                const SizedBox(height: TdSpace.md),
              ],
              for (final provider in FederatedProvider.values)
                if (federated.isAvailable(provider) &&
                    (value.linked ?? const []).any((l) => l.provider?.toJson() == provider.name.toUpperCase())) ...[
                  const SizedBox(height: TdSpace.md),
                  TdSecondaryButton(
                    label: l10n.reauthWith(providerLabel(provider)),
                    loading: _busy == provider,
                    onPressed: busy ? null : () => _run(provider, () => repository.reauthenticateWith(provider)),
                  ),
                ],
            ],
            AsyncError(:final error) => [TdInlineMessage.error(failureMessage(l10n, ApiFailure.from(error)))],
            _ => [const TdLoadingIndicator()],
          },
          const SizedBox(height: TdSpace.md),
          TdTextButton(label: l10n.commonCancel, onPressed: busy ? null : () => Navigator.of(context).pop(false)),
        ],
      ),
    );
  }

  void _confirmPassword(AccountRepository repository) {
    final password = _password.text;
    if (password.isEmpty) {
      setState(() => _error = AppLocalizations.of(context).authPasswordRequired);
      return;
    }
    _run('password', () async {
      await repository.reauthenticate(password);
      return true;
    });
  }
}
