import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/routes.dart';
import '../../../core/api/api_providers.dart' show tokenStoreProvider;
import '../../../core/design/design.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/session/app_session.dart';
import '../../../l10n/app_localizations.dart';
import '../../address_entry/data/commit_attempt_store.dart';
import '../../diagnostics/failure_messages.dart';
import '../data/account_repository.dart';
import '../data/file_sharer.dart';
import 'reauthentication.dart';
import 'settings_page.dart';

/// Centro de privacidade (M8): o que o app usa e para quê, em linguagem simples, e os atalhos de exportar e excluir.
/// Não cita base legal nem prazos (decisão do PO/jurídico) e não afirma conformidade com a LGPD.
class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = TdTheme.of(context).colors;
    final body = Theme.of(context).textTheme.bodyLarge;
    Widget item(IconData icon, String text) => ListTile(
      leading: Icon(icon),
      title: Text(text, style: body),
      contentPadding: const EdgeInsets.symmetric(horizontal: TdSpace.md, vertical: TdSpace.xxs),
    );
    return SettingsPage(
      title: l10n.settingsPrivacyCenter,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: TdSpace.xs),
          child: Text(l10n.privacyIntro, style: body?.copyWith(color: colors.textSecondary)),
        ),
        TdGroupedSection(
          header: l10n.privacyDataHeader,
          footer: l10n.privacyNotUsed,
          children: [
            item(Icons.person_outline, l10n.privacyDataAccount),
            item(Icons.local_shipping_outlined, l10n.privacyDataProfile),
            item(Icons.route_outlined, l10n.privacyDataRoutes),
            item(Icons.people_outline, l10n.privacyDataRecipients),
            item(Icons.chat_outlined, l10n.privacyDataCustomerPhone),
            item(Icons.photo_camera_outlined, l10n.privacyDataCamera),
            item(Icons.phone_iphone, l10n.privacyDataDevice),
          ],
        ),
        TdGroupedSection(
          header: l10n.privacyManageHeader,
          footer: l10n.privacyLegalNote,
          children: [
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
          ],
        ),
      ],
    );
  }
}

/// Exportação (M9): JSON gerado na hora pelo servidor (nada fica guardado lá), entregue pela folha de
/// compartilhamento do sistema. O share_plus grava o arquivo no cache temporário do app só para entregá-lo.
class ExportScreen extends ConsumerStatefulWidget {
  const ExportScreen({super.key});

  @override
  ConsumerState<ExportScreen> createState() => _ExportScreenState();
}

class _ExportScreenState extends ConsumerState<ExportScreen> {
  bool _busy = false;
  String? _error;

  Future<void> _export(BuildContext buttonContext) async {
    final l10n = AppLocalizations.of(context);
    final box = buttonContext.findRenderObject() as RenderBox?;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final json = await withRecentAuthentication(context, () => ref.read(accountRepositoryProvider).exportData());
      if (json == null || !mounted) {
        return;
      }
      await ref
          .read(fileSharerProvider)
          .shareJson(
            'trydrive-meus-dados.json',
            json,
            origin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
          );
      if (mounted) {
        showSettingsMessage(context, l10n.exportDone);
      }
    } on ApiFailure catch (e) {
      setState(() => _error = failureMessage(l10n, e));
    } on Object {
      // Folha de compartilhamento indisponível: nada foi salvo; o usuário pode tentar de novo.
      if (mounted) {
        setState(() => _error = l10n.errorGeneric);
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
    return SettingsPage(
      title: l10n.settingsExport,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: TdSpace.xs),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l10n.exportBody, style: Theme.of(context).textTheme.bodyLarge),
              const SizedBox(height: TdSpace.lg),
              TdInlineMessage.info(l10n.exportExcluded),
              const SizedBox(height: TdSpace.md),
              TdInlineMessage.info(l10n.exportShareHint),
              if (_error != null) ...[const SizedBox(height: TdSpace.lg), TdInlineMessage.error(_error!)],
              const SizedBox(height: TdSpace.xl),
              Builder(
                builder: (buttonContext) => TdPrimaryButton(
                  label: l10n.exportAction,
                  icon: Icons.ios_share,
                  loading: _busy,
                  onPressed: () => _export(buttonContext),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Exclusão de conta (M10): consequências → digitar EXCLUIR → confirmar → identidade recente → servidor bloqueia o
/// acesso, revoga as sessões e apaga (ou agenda, se houver carência) → o app limpa o aparelho e mostra o resultado
/// real na tela de entrar (nunca diz "apagado" quando ficou pendente).
class DeleteAccountScreen extends ConsumerStatefulWidget {
  const DeleteAccountScreen({super.key});

  @override
  ConsumerState<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends ConsumerState<DeleteAccountScreen> {
  final _confirmation = TextEditingController();
  bool _busy = false;
  String? _typeError;
  String? _error;

  @override
  void initState() {
    super.initState();
    // O aviso some assim que a pessoa corrige o texto (não fica vermelho com EXCLUIR já digitado).
    _confirmation.addListener(() {
      if (_typeError != null) setState(() => _typeError = null);
    });
  }

  @override
  void dispose() {
    _confirmation.dispose();
    super.dispose();
  }

  /// Conta excluída: apaga também a identificação da lista sem resposta que ela deixou neste aparelho (US-1220).
  Future<void> _forgetAccount(CommitAttemptStore attempts, String? account) async {
    if (account == null) {
      return;
    }
    try {
      await attempts.remove(account);
    } on Object {
      // Não impede sair da conta: o registro não tem endereço e vence sozinho.
    }
  }

  Future<void> _delete() async {
    final l10n = AppLocalizations.of(context);
    if (_confirmation.text.trim() != AccountRepository.deletionConfirmation) {
      setState(() => _typeError = l10n.deleteTypeError);
      return;
    }
    setState(() => _typeError = null);
    final confirmed = await showTdConfirmDialog(
      context,
      title: l10n.deleteConfirmTitle,
      message: l10n.deleteConfirmMessage,
      confirmLabel: l10n.deleteAction,
      cancelLabel: l10n.commonCancel,
      destructive: true,
    );
    if (!confirmed || !mounted) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final repository = ref.read(accountRepositoryProvider);
    final attempts = ref.read(commitAttemptStoreProvider);
    final tokens = ref.read(tokenStoreProvider);
    // Antes do pedido: depois dele a sessão pode já ter terminado, e o registro ficaria sem dono.
    final account = await tokens.read().then((s) => s?.tokens.accountId, onError: (_) => null);
    try {
      // Apple vinculada: código novo para o servidor revogar lá (TN3194). Sem ele, a exclusão segue mesmo assim.
      final methods = await repository.signInMethods();
      final hasApple = (methods.linked ?? const []).any((l) => l.provider?.toJson() == 'APPLE');
      final appleCode = hasApple ? await repository.appleAuthorizationCodeIfPossible() : null;
      if (!mounted) {
        return;
      }
      final result = await withRecentAuthentication(
        context,
        () => repository.requestDeletion(appleAuthorizationCode: appleCode),
      );
      if (result == null) {
        return;
      }
      final apple = AppleRevocationOutcome.fromJson(result.appleRevocation?.toJson());
      await _forgetAccount(attempts, account);
      ref
          .read(accountClosureNoticeProvider.notifier)
          .set(
            AccountClosureNotice(
              result.status?.toJson() == 'COMPLETED' ? AccountClosure.deleted : AccountClosure.deletionPending,
              appleManualRevocation: hasApple && apple.needsManualRevocation,
            ),
          );
      await ref.read(appSessionProvider.notifier).endedRemotely();
    } on ApiFailure catch (e) {
      if (mounted) {
        setState(() => _error = failureMessage(l10n, e));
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
    final body = Theme.of(context).textTheme.bodyLarge;
    Widget point(String text) => ListTile(
      leading: const Icon(Icons.remove),
      title: Text(text, style: body),
      contentPadding: const EdgeInsets.symmetric(horizontal: TdSpace.md, vertical: TdSpace.xxs),
    );
    return SettingsPage(
      title: l10n.settingsDeleteAccount,
      children: [
        TdGroupedSection(
          header: l10n.deleteWhatHeader,
          children: [
            point(l10n.deleteConsequenceSessions),
            point(l10n.deleteConsequenceData),
            point(l10n.deleteConsequenceEmail),
            point(l10n.deleteConsequenceReceipt),
          ],
        ),
        TdGroupedSection(
          children: [
            TdSettingsTile(
              icon: Icons.download_outlined,
              title: l10n.deleteExportHint,
              onTap: _busy ? null : () => context.push(AppRoutes.settingsExport),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: TdSpace.xs),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TdTextField(
                label: l10n.deleteTypeLabel,
                controller: _confirmation,
                enabled: !_busy,
                errorText: _typeError,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _delete(),
              ),
              if (_error != null) ...[const SizedBox(height: TdSpace.lg), TdInlineMessage.error(_error!)],
              const SizedBox(height: TdSpace.xl),
              TdSecondaryButton(label: l10n.deleteAction, destructive: true, loading: _busy, onPressed: _delete),
            ],
          ),
        ),
      ],
    );
  }
}
