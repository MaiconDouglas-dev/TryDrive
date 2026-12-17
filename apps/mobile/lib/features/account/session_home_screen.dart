import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/routes.dart';
import '../../core/design/design.dart';
import '../../l10n/app_localizations.dart';
import 'data/account_providers.dart';

/// Destino de quem tem sessão até a Home do ciclo 3.2.1 existir: confirma a sessão e leva aos Ajustes, onde ficam a
/// conta, as preferências e o "Sair da conta".
class SessionHomeScreen extends ConsumerWidget {
  const SessionHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        actions: [
          TdIconButton(
            icon: Icons.settings_outlined,
            semanticLabel: l10n.settingsOpen,
            onPressed: () => context.push(AppRoutes.settings),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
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
                TdSettingsTile(
                  icon: Icons.settings_outlined,
                  title: l10n.settingsTitle,
                  onTap: () => context.push(AppRoutes.settings),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
