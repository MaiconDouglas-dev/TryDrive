import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/routes.dart';
import '../../core/api/api_providers.dart';
import '../../core/design/design.dart';
import '../../core/session/app_session.dart';
import '../../l10n/app_localizations.dart';
import 'data/account_providers.dart';

/// Destino de quem tem sessão até a Home do ciclo 3.2.1 existir: confirma a sessão e permite sair.
class SessionHomeScreen extends ConsumerWidget {
  const SessionHomeScreen({super.key});

  Future<void> _logout(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showTdConfirmDialog(
      context,
      title: l10n.logoutConfirmTitle,
      message: l10n.logoutConfirmMessage,
      confirmLabel: l10n.logout,
      cancelLabel: l10n.commonCancel,
      destructive: true,
    );
    if (confirmed) {
      await ref.read(appSessionProvider.notifier).logout();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final devTools = ref.watch(appConfigProvider).devToolsEnabled;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(TdSpace.screen),
          children: [
            TdScreenHeader(title: l10n.homeSignedInTitle, subtitle: l10n.homeSignedInBody),
            const SizedBox(height: TdSpace.xxl),
            TdGroupedSection(
              children: [
                TdSettingsTile(
                  icon: Icons.workspace_premium_outlined,
                  title: l10n.homePlanLabel,
                  value: ref.watch(currentPlanProvider).value ?? '…',
                ),
                if (devTools)
                  TdSettingsTile(
                    icon: Icons.build_outlined,
                    title: l10n.devToolsTitle,
                    onTap: () => context.push(AppRoutes.devTools),
                  ),
                TdSettingsTile(
                  icon: Icons.logout,
                  title: l10n.logout,
                  destructive: true,
                  trailing: const SizedBox.shrink(),
                  onTap: () => _logout(context, ref),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
