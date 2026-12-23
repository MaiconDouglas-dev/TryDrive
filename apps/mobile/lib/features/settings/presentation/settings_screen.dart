import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_version.dart';
import '../../../app/routes.dart';
import '../../../core/api/api_providers.dart';
import '../../../core/api/generated/delivery_api.dart';
import '../../../core/design/design.dart';
import '../../../core/preferences/device_preferences.dart';
import '../../../core/session/app_session.dart';
import '../../../l10n/app_localizations.dart';
import '../data/account_providers.dart';
import 'settings_page.dart';

/// Ajustes (CTO REVIEW 010, M3): conta, preferências, privacidade, sobre e sair. Só aparece o que funciona; nada
/// pede permissão do aparelho. Valores vêm de consultas leves, carregadas ao abrir.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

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
    final preferences = ref.watch(devicePreferencesProvider);
    final navApp = ref.watch(profileProvider).value?.navApp;
    final devTools = ref.watch(appConfigProvider).devToolsEnabled;
    return SettingsPage(
      title: l10n.settingsTitle,
      children: [
        TdGroupedSection(
          header: l10n.settingsGroupAccount,
          children: [
            TdSettingsTile(
              icon: Icons.person_outline,
              title: l10n.settingsMyAccount,
              onTap: () => context.push(AppRoutes.settingsAccount),
            ),
            TdSettingsTile(
              icon: Icons.key_outlined,
              title: l10n.settingsSignInMethods,
              onTap: () => context.push(AppRoutes.settingsSignInMethods),
            ),
            TdSettingsTile(
              icon: Icons.devices_outlined,
              title: l10n.settingsSecurity,
              onTap: () => context.push(AppRoutes.settingsSecurity),
            ),
          ],
        ),
        TdGroupedSection(
          header: l10n.settingsGroupPreferences,
          children: [
            TdSettingsTile(
              icon: Icons.contrast,
              title: l10n.settingsAppearance,
              value: themeLabel(l10n, preferences.theme),
              onTap: () => context.push(AppRoutes.settingsAppearance),
            ),
            TdSettingsTile(
              icon: Icons.navigation_outlined,
              title: l10n.settingsNavigationApp,
              value: navApp == null ? null : navAppLabel(l10n, navApp.toJson()),
              onTap: () => context.push(AppRoutes.settingsNavigationApp),
            ),
            TdSettingsTile(
              icon: Icons.vibration,
              title: l10n.settingsSoundsHaptics,
              onTap: () => context.push(AppRoutes.settingsSounds),
            ),
          ],
        ),
        TdGroupedSection(
          header: l10n.settingsGroupPrivacy,
          footer: l10n.settingsPermissionsFooter,
          children: [
            TdSettingsTile(
              icon: Icons.privacy_tip_outlined,
              title: l10n.settingsPrivacyCenter,
              onTap: () => context.push(AppRoutes.settingsPrivacy),
            ),
            TdSettingsTile(
              icon: Icons.download_outlined,
              title: l10n.settingsExport,
              onTap: () => context.push(AppRoutes.settingsExport),
            ),
            TdSettingsTile(
              icon: Icons.delete_outline,
              title: l10n.settingsDeleteAccount,
              destructive: true,
              onTap: () => context.push(AppRoutes.settingsDeleteAccount),
            ),
            // Informativo (sem toque): a câmera é a única permissão pedida; permissão nova exige texto novo.
            TdSettingsTile(
              icon: Icons.verified_user_outlined,
              title: l10n.settingsPermissions,
              value: l10n.settingsPermissionsCamera,
            ),
          ],
        ),
        TdGroupedSection(
          header: l10n.settingsGroupAbout,
          footer: l10n.settingsLegalPending,
          children: [TdSettingsTile(icon: Icons.info_outline, title: l10n.settingsVersion, value: appVersionLabel)],
        ),
        if (devTools)
          TdGroupedSection(
            header: l10n.settingsGroupDevelopment,
            children: [
              TdSettingsTile(
                icon: Icons.build_outlined,
                title: l10n.devToolsTitle,
                onTap: () => context.push(AppRoutes.devTools),
              ),
            ],
          ),
        TdGroupedSection(
          children: [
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
    );
  }
}

String themeLabel(AppLocalizations l10n, ThemeMode mode) => switch (mode) {
  ThemeMode.system => l10n.appearanceSystem,
  ThemeMode.light => l10n.appearanceLight,
  ThemeMode.dark => l10n.appearanceDark,
};

String navAppLabel(AppLocalizations l10n, String value) => switch (value) {
  'WAZE' => l10n.navAppWaze,
  'GOOGLE_MAPS' => l10n.navAppGoogleMaps,
  'APPLE_MAPS' => l10n.navAppAppleMaps,
  _ => l10n.navAppAsk,
};

/// Apple Maps só existe no iOS; no Android a opção não aparece.
List<ProfileRequestNavApp> navAppChoices() => [
  ProfileRequestNavApp.ask,
  ProfileRequestNavApp.waze,
  ProfileRequestNavApp.googleMaps,
  if (defaultTargetPlatform == TargetPlatform.iOS) ProfileRequestNavApp.appleMaps,
];
