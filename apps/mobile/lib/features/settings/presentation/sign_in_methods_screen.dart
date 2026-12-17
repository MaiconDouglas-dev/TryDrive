import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api/generated/delivery_api.dart';
import '../../../core/design/design.dart';
import '../../../core/network/api_failure.dart';
import '../../../l10n/app_localizations.dart';
import '../../auth/data/federated_sign_in.dart';
import '../../diagnostics/failure_messages.dart';
import '../data/account_providers.dart';
import '../data/account_repository.dart';
import 'reauthentication.dart';
import 'settings_page.dart';

/// Métodos de acesso (M7): senha e provedores. Vincular e desvincular exigem identidade confirmada há pouco; nunca há
/// vínculo por e-mail igual; o último método não sai. Um provedor só aparece se estiver ligado no servidor E no app
/// (credenciais externas ainda não configuradas deixam a seção sem provedores, sem botão morto).
class SignInMethodsScreen extends ConsumerStatefulWidget {
  const SignInMethodsScreen({super.key});

  @override
  ConsumerState<SignInMethodsScreen> createState() => _SignInMethodsScreenState();
}

class _SignInMethodsScreenState extends ConsumerState<SignInMethodsScreen> {
  FederatedProvider? _busy;
  bool _appleManual = false;

  Future<void> _link(FederatedProvider provider) async {
    final l10n = AppLocalizations.of(context);
    final name = providerLabel(provider);
    setState(() => _busy = provider);
    try {
      final linked = await withRecentAuthentication(context, () => ref.read(accountRepositoryProvider).link(provider));
      if (linked == true && mounted) {
        showSettingsMessage(context, l10n.methodsLinkedDone(name));
      }
    } on ApiFailure catch (e) {
      if (mounted) {
        showSettingsMessage(context, switch (e) {
          ConflictFailure(code: 'IDENTITY_IN_USE') => l10n.methodsInUse(name),
          ConflictFailure(code: 'PROVIDER_ALREADY_LINKED') => l10n.methodsAlreadyLinked(name),
          _ => failureMessage(l10n, e),
        });
      }
    } finally {
      ref.invalidate(signInMethodsProvider);
      if (mounted) {
        setState(() => _busy = null);
      }
    }
  }

  Future<void> _unlink(FederatedProvider provider) async {
    final l10n = AppLocalizations.of(context);
    final name = providerLabel(provider);
    final confirmed = await showTdConfirmDialog(
      context,
      title: l10n.methodsUnlinkTitle(name),
      message: l10n.methodsUnlinkMessage(name),
      confirmLabel: l10n.methodsUnlink(name),
      cancelLabel: l10n.commonCancel,
      destructive: true,
    );
    if (!confirmed || !mounted) {
      return;
    }
    setState(() => _busy = provider);
    try {
      final outcome = await withRecentAuthentication(
        context,
        () => ref.read(accountRepositoryProvider).unlink(provider),
      );
      if (outcome != null && mounted) {
        setState(() => _appleManual = provider == FederatedProvider.apple && outcome.needsManualRevocation);
        showSettingsMessage(context, l10n.methodsUnlinkedDone(name));
      }
    } on ApiFailure catch (e) {
      if (mounted) {
        showSettingsMessage(context, switch (e) {
          ConflictFailure(code: 'LAST_SIGN_IN_METHOD') => l10n.methodsLastMethod,
          _ => failureMessage(l10n, e),
        });
      }
    } finally {
      ref.invalidate(signInMethodsProvider);
      if (mounted) {
        setState(() => _busy = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final federated = ref.watch(federatedSignInProvider);
    final methods = ref.watch(signInMethodsProvider);
    return SettingsPage(
      title: l10n.settingsSignInMethods,
      children: [
        AsyncSection(
          value: methods,
          onRetry: () => ref.invalidate(signInMethodsProvider),
          builder: (data) {
            final shown = [
              for (final provider in FederatedProvider.values)
                if (_isLinked(data, provider) || (_serverOffers(data, provider) && federated.isAvailable(provider)))
                  provider,
            ];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TdGroupedSection(
                  footer: shown.isEmpty ? l10n.methodsOnlyPassword : l10n.methodsFooter,
                  children: [
                    TdSettingsTile(
                      icon: Icons.password,
                      title: l10n.methodsPassword,
                      value: (data.password ?? false) ? l10n.methodsConfigured : l10n.methodsNotConfigured,
                    ),
                    for (final provider in shown)
                      _ProviderTile(
                        provider: provider,
                        linked: _isLinked(data, provider),
                        busy: _busy == provider,
                        // Desvincular não depende do SDK no aparelho; vincular depende.
                        onLink: _busy != null || !federated.isAvailable(provider) ? null : () => _link(provider),
                        onUnlink: _busy != null ? null : () => _unlink(provider),
                      ),
                  ],
                ),
                if (_appleManual) ...[
                  const SizedBox(height: TdSpace.lg),
                  TdInlineMessage.info(l10n.appleManualRevocation),
                ],
              ],
            );
          },
        ),
      ],
    );
  }

  static bool _isLinked(SignInMethods data, FederatedProvider provider) =>
      (data.linked ?? const []).any((l) => l.provider?.toJson() == provider.name.toUpperCase());

  static bool _serverOffers(SignInMethods data, FederatedProvider provider) =>
      (data.available ?? const []).any((a) => a.toJson() == provider.name.toUpperCase());
}

class _ProviderTile extends StatelessWidget {
  const _ProviderTile({
    required this.provider,
    required this.linked,
    required this.busy,
    required this.onLink,
    required this.onUnlink,
  });

  final FederatedProvider provider;
  final bool linked;
  final bool busy;
  final VoidCallback? onLink;
  final VoidCallback? onUnlink;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = TdTheme.of(context).colors;
    final name = providerLabel(provider);
    final action = linked
        ? TextButton(
            onPressed: onUnlink,
            style: TextButton.styleFrom(foregroundColor: colors.error, padding: EdgeInsets.zero),
            child: Text(l10n.methodsUnlink(name)),
          )
        : onLink == null
        ? null
        : TextButton(
            onPressed: onLink,
            style: TextButton.styleFrom(padding: EdgeInsets.zero),
            child: Text(l10n.methodsLink(name)),
          );
    // Ação abaixo do estado (não à direita): cabe em 320 pt com texto ampliado.
    return ListTile(
      leading: Icon(provider == FederatedProvider.apple ? Icons.apple : Icons.account_circle_outlined),
      title: Text(name),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(linked ? l10n.methodsLinked : l10n.methodsNotLinked, style: TextStyle(color: colors.textSecondary)),
          if (busy)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: TdSpace.sm),
              child: SizedBox.square(dimension: 24, child: CircularProgressIndicator.adaptive(strokeWidth: 2)),
            )
          else
            ?action,
        ],
      ),
    );
  }
}
