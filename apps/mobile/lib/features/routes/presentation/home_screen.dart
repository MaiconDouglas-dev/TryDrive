import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/routes.dart';
import '../../../core/api/generated/delivery_api.dart';
import '../../../core/design/design.dart';
import '../../../core/network/api_failure.dart';
import '../../../l10n/app_localizations.dart';
import '../../address_entry/application/address_entry_controller.dart';
import '../../diagnostics/failure_messages.dart';
import '../application/home_providers.dart';
import 'route_screen.dart' show RouteProgressSummary, nextStop, stopTitle;

/// Início de quem entrou (ciclo 3.2.1): rotas do dia local e a entrada de endereços. Abre na hora; as rotas chegam
/// depois, com carregamento, lista vazia e erro distintos. Abrir a tela nunca cria rota.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final day = ref.watch(localDayProvider);
    final routes = ref.watch(todayRoutesProvider);
    final draft = ref.watch(addressEntryProvider);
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
        child: RefreshIndicator.adaptive(
          onRefresh: () => ref.refresh(todayRoutesProvider.future).then<void>((_) {}, onError: (_) {}),
          child: ListView(
            padding: const EdgeInsets.all(TdSpace.screen),
            children: [
              TdScreenHeader(
                title: l10n.homeTodayTitle,
                subtitle: MaterialLocalizations.of(context).formatFullDate(day),
              ),
              const SizedBox(height: TdSpace.xl),
              if (draft.recordUnreadable || (draft.hasDraft && draft.phase != EntryPhase.done)) ...[
                const _DraftCard(),
                const SizedBox(height: TdSpace.xl),
              ],
              switch (routes) {
                AsyncData(:final value) => value.isEmpty ? const _EmptyRoutes() : _RoutesList(routes: value),
                AsyncError(:final error) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: TdSpace.xl),
                  child: TdErrorView(
                    title: l10n.homeRoutesLoadError,
                    message: failureMessage(l10n, ApiFailure.from(error)),
                    onRetry: () => ref.invalidate(todayRoutesProvider),
                  ),
                ),
                _ => const Padding(
                  padding: EdgeInsets.symmetric(vertical: TdSpace.xxl),
                  child: TdLoadingIndicator(),
                ),
              },
            ],
          ),
        ),
      ),
    );
  }
}

/// Atalhos diretos quando ainda não há rota hoje.
class _EmptyRoutes extends StatelessWidget {
  const _EmptyRoutes();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final colors = TdTheme.of(context).colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.homeEmptyTitle, style: text.headlineSmall),
        const SizedBox(height: TdSpace.xs),
        Text(l10n.homeEmptyBody, style: text.bodyLarge?.copyWith(color: colors.textSecondary)),
        const SizedBox(height: TdSpace.xl),
        TdPrimaryButton(
          label: l10n.homeTypeAddress,
          icon: Icons.keyboard_outlined,
          onPressed: () => context.push(AppRoutes.entryForm),
        ),
        const SizedBox(height: TdSpace.sm),
        TdSecondaryButton(
          label: l10n.homePasteList,
          icon: Icons.content_paste_outlined,
          onPressed: () => context.push(AppRoutes.entryPaste),
        ),
        const SizedBox(height: TdSpace.sm),
        TdSecondaryButton(
          label: l10n.homeReadLabel,
          icon: Icons.document_scanner_outlined,
          onPressed: () => context.push(AppRoutes.entryLabel),
        ),
      ],
    );
  }
}

class _RoutesList extends ConsumerWidget {
  const _RoutesList({required this.routes});

  final List<RouteSummary> routes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final selected = effectiveRouteId(routes, ref.watch(selectedRouteProvider));
    final several = routes.length > 1;
    final current = routes.where((r) => r.id == selected).firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (several) ...[
          TdGroupedSection(
            header: l10n.homeChooseRoute,
            children: [
              for (final route in routes)
                TdChoiceTile(
                  title: route.name ?? '',
                  subtitle: routeSubtitle(l10n, route),
                  selected: route.id == selected,
                  onTap: () => ref.read(selectedRouteProvider.notifier).select(route.id),
                ),
            ],
          ),
          if (current != null) const SizedBox(height: TdSpace.xl),
        ],
        if (current != null) _TodayCard(route: current, named: !several),
        const SizedBox(height: TdSpace.xl),
        _AddStopButton(routeId: selected),
      ],
    );
  }
}

/// O dia num relance: quanto já foi entregue, o que falta e a entrada para a rota.
class _TodayCard extends ConsumerWidget {
  const _TodayCard({required this.route, required this.named});

  final RouteSummary route;

  /// Mostra nome e estado; com várias rotas, a lista acima já mostra.
  final bool named;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final id = route.id;
    final details = id == null ? null : ref.watch(routeDetailsProvider(id)).value;
    final next = details == null ? null : nextStop(details);
    return TdCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (named) ...[
            Text(route.name ?? '', style: text.titleLarge),
            const SizedBox(height: TdSpace.xxs),
            Text(
              routeSubtitle(l10n, route),
              style: text.bodyMedium?.copyWith(color: TdTheme.of(context).colors.textSecondary),
            ),
            const SizedBox(height: TdSpace.lg),
          ],
          RouteProgressSummary(progress: route.progress),
          if (next != null) ...[
            const SizedBox(height: TdSpace.lg),
            Text(l10n.routeNext, style: text.bodyMedium?.copyWith(color: TdTheme.of(context).colors.accentText)),
            const SizedBox(height: TdSpace.xxs),
            Text(stopTitle(l10n, next), style: text.titleLarge),
          ],
          if (id != null) ...[
            const SizedBox(height: TdSpace.lg),
            TdPrimaryButton(
              label: l10n.homeOpenRoute,
              icon: Icons.route_outlined,
              onPressed: () => context.push(AppRoutes.route(id)),
            ),
          ],
        ],
      ),
    );
  }
}

/// "Adicionar parada": menu ancorado no botão com as duas entradas. O foco volta ao botão quando o menu fecha.
class _AddStopButton extends ConsumerStatefulWidget {
  const _AddStopButton({required this.routeId});

  final String? routeId;

  @override
  ConsumerState<_AddStopButton> createState() => _AddStopButtonState();
}

class _AddStopButtonState extends ConsumerState<_AddStopButton> {
  final _focus = FocusNode(debugLabel: 'add-stop');

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _open(String path) {
    final entry = ref.read(addressEntryProvider.notifier);
    final routeId = widget.routeId;
    // A rota marcada na Home vira o destino; sem rota marcada, a conferência pede a escolha.
    // Com uma pendência na conferência, a leitura de etiquetas não abre: o destino em dúvida fica como está.
    if (path != AppRoutes.entryLabel || ref.read(addressEntryProvider).acceptsScans) {
      routeId == null ? entry.clearTarget() : entry.chooseExisting(routeId);
    }
    context.push(path);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return MenuAnchor(
      childFocusNode: _focus,
      alignmentOffset: const Offset(0, TdSpace.xxs),
      menuChildren: [
        MenuItemButton(
          leadingIcon: const Icon(Icons.keyboard_outlined),
          onPressed: () => _open(AppRoutes.entryForm),
          child: Text(l10n.homeTypeAddress),
        ),
        MenuItemButton(
          leadingIcon: const Icon(Icons.content_paste_outlined),
          onPressed: () => _open(AppRoutes.entryPaste),
          child: Text(l10n.homePasteList),
        ),
        MenuItemButton(
          leadingIcon: const Icon(Icons.document_scanner_outlined),
          onPressed: () => _open(AppRoutes.entryLabel),
          child: Text(l10n.homeReadLabel),
        ),
      ],
      builder: (context, controller, child) => TdSecondaryButton(
        label: l10n.homeAddStop,
        icon: Icons.add,
        focusNode: _focus,
        onPressed: () => controller.isOpen ? controller.close() : controller.open(),
      ),
    );
  }
}

/// Lista em conferência que ficou para depois (navegação, segundo plano): continuar ou descartar.
class _DraftCard extends ConsumerWidget {
  const _DraftCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final state = ref.watch(addressEntryProvider);
    final count = state.batch?.lines?.length ?? state.preview.count;
    if (state.recordUnreadable) {
      return TdGroupedSection(
        children: [
          TdSettingsTile(
            icon: Icons.pending_actions_outlined,
            title: l10n.homeDoubtTitle,
            subtitle: l10n.homeRecordUnreadableBody,
            onTap: () => context.push(AppRoutes.entryReview),
          ),
        ],
      );
    }
    return TdGroupedSection(
      children: [
        TdSettingsTile(
          icon: Icons.pending_actions_outlined,
          title: state.commitUncertain ? l10n.homeDoubtTitle : l10n.homeDraftTitle,
          subtitle: state.commitUncertain ? l10n.homeDoubtBody : l10n.homeDraftBody(count),
          onTap: () => context.push(AppRoutes.entryReview),
        ),
        TdSettingsTile(
          icon: Icons.delete_outline,
          title: l10n.homeDraftDiscard,
          destructive: true,
          onTap: state.busy ? null : () => confirmDiscard(context, ref),
        ),
      ],
    );
  }
}

/// Pergunta antes de apagar a lista em conferência.
Future<bool> confirmDiscard(BuildContext context, WidgetRef ref) async {
  final l10n = AppLocalizations.of(context);
  final ok = await showTdConfirmDialog(
    context,
    title: l10n.entryDiscardTitle,
    message: switch (ref.read(addressEntryProvider)) {
      AddressEntryState(commitUncertain: true) => l10n.entryDiscardUncertainBody,
      AddressEntryState(decision: _?) => l10n.entryDiscardDecisionBody,
      _ => l10n.entryDiscardBody,
    },
    confirmLabel: l10n.entryDiscardConfirm,
    cancelLabel: l10n.commonCancel,
    destructive: true,
  );
  if (ok) {
    ref.read(addressEntryProvider.notifier).discard();
  }
  return ok;
}

String routeSubtitle(AppLocalizations l10n, RouteSummary route) {
  final status = switch (route.status) {
    RouteSummaryStatus.inProgress => l10n.homeRouteStatusInProgress,
    RouteSummaryStatus.completed => l10n.homeRouteStatusCompleted,
    _ => l10n.homeRouteStatusPlanning,
  };
  final p = route.progress;
  return '$status · ${l10n.homeRouteProgress(p?.stops ?? 0, p?.parcels ?? 0, p?.delivered ?? 0)}';
}
