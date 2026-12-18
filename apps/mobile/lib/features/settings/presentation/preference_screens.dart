import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api/generated/delivery_api.dart';
import '../../../core/design/design.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/preferences/device_preferences.dart';
import '../../../l10n/app_localizations.dart';
import '../../diagnostics/failure_messages.dart';
import '../data/account_providers.dart';
import '../data/account_repository.dart';
import 'settings_page.dart';
import 'settings_screen.dart';

/// Tema deste aparelho. Aplica na hora; se não der para gravar, avisa que vale até fechar o app.
class AppearanceScreen extends ConsumerWidget {
  const AppearanceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final current = ref.watch(devicePreferencesProvider);
    return SettingsPage(
      title: l10n.settingsAppearance,
      children: [
        TdGroupedSection(
          footer: l10n.settingsDeviceOnly,
          children: [
            for (final mode in const [ThemeMode.light, ThemeMode.dark, ThemeMode.system])
              TdChoiceTile(
                title: themeLabel(l10n, mode),
                selected: current.theme == mode,
                onTap: () => _save(context, ref, current.copyWith(theme: mode)),
              ),
          ],
        ),
      ],
    );
  }
}

/// Vibração deste aparelho. O app ainda não emite sons, então não há opção de som (nada de controle sem efeito).
class SoundsScreen extends ConsumerWidget {
  const SoundsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final current = ref.watch(devicePreferencesProvider);
    return SettingsPage(
      title: l10n.settingsSoundsHaptics,
      children: [
        TdGroupedSection(
          footer: l10n.soundsFooter,
          children: [
            TdSwitchTile(
              icon: Icons.vibration,
              title: l10n.hapticsToggle,
              value: current.haptics,
              onChanged: (value) => _save(context, ref, current.copyWith(haptics: value)),
            ),
          ],
        ),
      ],
    );
  }
}

Future<void> _save(BuildContext context, WidgetRef ref, DevicePreferences next) async {
  final message = AppLocalizations.of(context).settingsSaveFailed;
  try {
    await ref.read(devicePreferencesProvider.notifier).update(next);
  } on Object {
    if (context.mounted) {
      showSettingsMessage(context, message);
    }
  }
}

/// App de navegação preferido: fica na conta (`/me`), vale em todos os aparelhos. Abrir a navegação é do ciclo 3.4.
class NavigationAppScreen extends ConsumerStatefulWidget {
  const NavigationAppScreen({super.key});

  @override
  ConsumerState<NavigationAppScreen> createState() => _NavigationAppScreenState();
}

class _NavigationAppScreenState extends ConsumerState<NavigationAppScreen> {
  String? _saving;

  Future<void> _select(ProfileResponse profile, ProfileRequestNavApp choice) async {
    final l10n = AppLocalizations.of(context);
    setState(() => _saving = choice.toJson());
    try {
      await ref.read(accountRepositoryProvider).updateProfile(profile, navApp: choice);
      ref.invalidate(profileProvider);
    } on ApiFailure catch (e) {
      if (mounted) {
        showSettingsMessage(context, e is ConflictFailure ? l10n.accountConflict : failureMessage(l10n, e));
        ref.invalidate(profileProvider);
      }
    } finally {
      if (mounted) {
        setState(() => _saving = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final profile = ref.watch(profileProvider);
    return SettingsPage(
      title: l10n.settingsNavigationApp,
      children: [
        AsyncSection(
          value: profile,
          onRetry: () => ref.invalidate(profileProvider),
          builder: (data) {
            final selected = _saving ?? data.navApp?.toJson();
            return TdGroupedSection(
              footer: l10n.navAppFooter,
              children: [
                for (final choice in navAppChoices())
                  TdChoiceTile(
                    title: navAppLabel(l10n, choice.toJson()),
                    selected: selected == choice.toJson(),
                    onTap: _saving != null ? null : () => _select(data, choice),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}
