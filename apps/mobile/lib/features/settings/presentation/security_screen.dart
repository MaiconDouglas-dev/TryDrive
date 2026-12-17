import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api/generated/delivery_api.dart';
import '../../../core/design/design.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/session/app_session.dart';
import '../../../l10n/app_localizations.dart';
import '../../diagnostics/failure_messages.dart';
import '../data/account_providers.dart';
import '../data/account_repository.dart';
import 'settings_page.dart';

/// Segurança e sessões (M6): aparelhos com sessão ativa (sem tokens na resposta), encerrar um, os outros ou todos.
/// Encerrar tem efeito imediato no servidor: o access token daquele aparelho para de valer na próxima chamada.
class SecurityScreen extends ConsumerStatefulWidget {
  const SecurityScreen({super.key});

  @override
  ConsumerState<SecurityScreen> createState() => _SecurityScreenState();
}

class _SecurityScreenState extends ConsumerState<SecurityScreen> {
  bool _busy = false;

  Future<void> _act({
    required String title,
    required String message,
    required String confirmLabel,
    required Future<void> Function(AccountRepository repository) action,
    String? done,
  }) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showTdConfirmDialog(
      context,
      title: title,
      message: message,
      confirmLabel: confirmLabel,
      cancelLabel: l10n.commonCancel,
      destructive: true,
    );
    if (!confirmed || !mounted) {
      return;
    }
    setState(() => _busy = true);
    try {
      await action(ref.read(accountRepositoryProvider));
      if (mounted && done != null) {
        showSettingsMessage(context, done);
      }
    } on ApiFailure catch (e) {
      if (mounted) {
        showSettingsMessage(context, failureMessage(l10n, e));
      }
    } finally {
      ref.invalidate(sessionsProvider);
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final sessions = ref.watch(sessionsProvider);
    return SettingsPage(
      title: l10n.settingsSecurity,
      children: [
        AsyncSection(
          value: sessions,
          onRetry: () => ref.invalidate(sessionsProvider),
          builder: (list) {
            final ordered = [...list]..sort((a, b) => (b.current ?? false) ? 1 : ((a.current ?? false) ? -1 : 0));
            final others = ordered.where((s) => !(s.current ?? false)).length;
            return Column(
              children: [
                TdGroupedSection(
                  header: l10n.securitySessionsHeader,
                  footer: l10n.securityFooter,
                  children: [
                    for (final session in ordered)
                      _SessionTile(
                        session: session,
                        onEnd: _busy || (session.current ?? false) || session.id == null
                            ? null
                            : () => _act(
                                title: l10n.securityEndSessionTitle,
                                message: l10n.securityEndSessionMessage,
                                confirmLabel: l10n.securityEndSession,
                                action: (r) => r.revokeSession(session.id!),
                              ),
                      ),
                  ],
                ),
                const SizedBox(height: TdSpace.xl),
                TdGroupedSection(
                  children: [
                    if (others > 0)
                      TdSettingsTile(
                        icon: Icons.phonelink_erase_outlined,
                        title: l10n.securityEndOthers,
                        destructive: true,
                        trailing: const SizedBox.shrink(),
                        onTap: _busy
                            ? null
                            : () => _act(
                                title: l10n.securityEndOthersTitle,
                                message: l10n.securityEndOthersMessage,
                                confirmLabel: l10n.securityEndOthers,
                                done: l10n.securityEndOthersDone,
                                action: (r) => r.revokeOtherSessions(),
                              ),
                      ),
                    TdSettingsTile(
                      icon: Icons.logout,
                      title: l10n.securityEndAll,
                      destructive: true,
                      trailing: const SizedBox.shrink(),
                      onTap: _busy
                          ? null
                          : () => _act(
                              title: l10n.securityEndAllTitle,
                              message: l10n.securityEndAllMessage,
                              confirmLabel: l10n.securityEndAll,
                              action: (r) async {
                                await r.revokeAllSessions();
                                await ref.read(appSessionProvider.notifier).endedRemotely();
                              },
                            ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _SessionTile extends StatelessWidget {
  const _SessionTile({required this.session, required this.onEnd});

  final SessionView session;
  final VoidCallback? onEnd;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = TdTheme.of(context).colors;
    final dates = MaterialLocalizations.of(context);
    final current = session.current ?? false;
    final (icon, platform) = switch (session.platform?.toJson()) {
      'ANDROID' => (Icons.phone_android, l10n.securityPlatformAndroid),
      'IOS' => (Icons.phone_iphone, l10n.securityPlatformIos),
      _ => (Icons.devices_other, l10n.securityPlatformOther),
    };
    // O app manda só a plataforma como rótulo ("iOS", "android"); um nome que diga mais (outro cliente, versão
    // futura) aparece como título. Texto do próprio usuário, exibido como texto simples.
    final label = session.deviceLabel?.trim();
    final generic = {platform.toLowerCase(), session.platform?.toJson().toLowerCase()};
    final name = label == null || label.isEmpty || generic.contains(label.toLowerCase()) ? null : label;
    final seen = session.lastSeenAt?.toLocal();
    final when = seen == null
        ? null
        : '${dates.formatShortDate(seen)} ${dates.formatTimeOfDay(TimeOfDay.fromDateTime(seen))}';
    // A ação fica abaixo do texto (não à direita): cabe em 320 pt com texto ampliado.
    return ListTile(
      leading: Icon(icon),
      title: Text(current ? l10n.securityThisDevice : name ?? platform),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [if (current || name != null) platform, if (when != null) l10n.securityLastActivity(when)].join(' · '),
            style: TextStyle(color: colors.textSecondary),
          ),
          if (onEnd != null)
            TextButton(
              onPressed: onEnd,
              style: TextButton.styleFrom(foregroundColor: colors.error, padding: EdgeInsets.zero),
              child: Text(l10n.securityEndSession),
            ),
        ],
      ),
    );
  }
}
