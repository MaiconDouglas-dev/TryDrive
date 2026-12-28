import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api/generated/delivery_api.dart';
import '../../../core/design/design.dart';
import '../../../core/network/api_failure.dart';
import '../../../l10n/app_localizations.dart';
import '../../customer_contact/presentation/notify_customer_sheet.dart';
import '../../diagnostics/failure_messages.dart';
import '../application/home_providers.dart';

/// A rota para trabalhar: quanto falta, a próxima parada em destaque e o resto na ordem do servidor. Só leitura; a
/// única ação é avisar o cliente.
class RouteScreen extends ConsumerWidget {
  const RouteScreen({required this.routeId, super.key});

  final String routeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final route = ref.watch(routeDetailsProvider(routeId));
    Future<void> refresh() => ref.refresh(routeDetailsProvider(routeId).future).then<void>((_) {}, onError: (_) {});
    return Scaffold(
      appBar: AppBar(title: Text(route.value?.name ?? l10n.routeTitle)),
      body: SafeArea(
        top: false,
        child: switch (route) {
          AsyncValue(:final value?) => RefreshIndicator.adaptive(
            onRefresh: refresh,
            child: _RouteBody(route: value, stale: route.hasError),
          ),
          AsyncError(:final error) => Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(TdSpace.screen),
              child: TdErrorView(
                title: l10n.routeLoadError,
                message: failureMessage(l10n, ApiFailure.from(error)),
                onRetry: () => ref.invalidate(routeDetailsProvider(routeId)),
              ),
            ),
          ),
          _ => const Center(child: TdLoadingIndicator()),
        },
      ),
    );
  }
}

class _RouteBody extends StatelessWidget {
  const _RouteBody({required this.route, required this.stale});

  final RouteDetails route;

  /// A última atualização falhou: o que aparece é o que já estava aqui.
  final bool stale;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final stops = _inOrder(route);
    final open = [
      for (final s in stops)
        if (s.status != StopViewStatus.completed) s,
    ];
    final done = [
      for (final s in stops)
        if (s.status == StopViewStatus.completed) s,
    ];
    final next = nextStop(route);
    final rest = [
      for (final s in open)
        if (!identical(s, next)) s,
    ];
    const side = EdgeInsets.symmetric(horizontal: TdSpace.screen);
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.all(TdSpace.screen),
          sliver: SliverList.list(
            children: [
              if (stale) ...[TdInlineMessage.warning(l10n.routeStale), const SizedBox(height: TdSpace.lg)],
              RouteProgressSummary(progress: route.progress),
              if (stops.isEmpty) ...[
                const SizedBox(height: TdSpace.xl),
                TdInlineMessage.info(l10n.routeEmpty),
              ] else if (next == null) ...[
                const SizedBox(height: TdSpace.xl),
                TdInlineMessage.success(l10n.routeAllDone),
              ] else ...[
                const SizedBox(height: TdSpace.xl),
                _NextStop(stop: next),
              ],
            ],
          ),
        ),
        if (rest.isNotEmpty) ...[
          SliverPadding(
            padding: side,
            sliver: SliverToBoxAdapter(
              child: _ListHeader(title: l10n.routeThen, note: _orderNote(l10n)),
            ),
          ),
          SliverPadding(
            padding: side,
            sliver: _StopList(stops: rest),
          ),
        ],
        if (done.isNotEmpty) ...[
          SliverPadding(
            padding: side.copyWith(top: TdSpace.xl),
            sliver: SliverToBoxAdapter(child: _ListHeader(title: l10n.routeDone)),
          ),
          SliverPadding(
            padding: side,
            sliver: _StopList(stops: done),
          ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: TdSpace.huge)),
      ],
    );
  }

  /// Só chama a ordem de "melhor" se o servidor provou; sem otimização, diz que é a ordem da lista.
  String _orderNote(AppLocalizations l10n) => switch (route.currentVersion?.quality) {
    VersionViewQuality.optimal => l10n.routeOrderOptimal,
    VersionViewQuality.feasibleApproximate => l10n.routeOrderApproximate,
    _ => l10n.routeOrderManual,
  };
}

/// "2 de 5 entregas" com a barra e o que falta.
class RouteProgressSummary extends StatelessWidget {
  const RouteProgressSummary({required this.progress, super.key});

  final Progress? progress;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final p = progress;
    final (delivered, parcels) = (p?.delivered ?? 0, p?.parcels ?? 0);
    final left = (p?.stops ?? 0) - (p?.stopsCompleted ?? 0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.routeDelivered(delivered, parcels), style: text.headlineSmall),
        const SizedBox(height: TdSpace.sm),
        TdProgressBar(value: parcels == 0 ? 0 : delivered / parcels),
        const SizedBox(height: TdSpace.xs),
        Text(
          l10n.routeStopsLeft(left),
          style: text.bodyMedium?.copyWith(color: TdTheme.of(context).colors.textSecondary),
        ),
      ],
    );
  }
}

class _NextStop extends StatelessWidget {
  const _NextStop({required this.stop});

  final StopView stop;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final colors = TdTheme.of(context).colors;
    final parcels = openParcels(stop);
    return TdCard(
      highlighted: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.routeNext, style: text.bodyMedium?.copyWith(color: colors.accentText)),
          const SizedBox(height: TdSpace.xs),
          Semantics(header: true, child: Text(stopTitle(l10n, stop), style: text.headlineSmall)),
          const SizedBox(height: TdSpace.xxs),
          Text(stopPlace(l10n, stop), style: text.bodyLarge?.copyWith(color: colors.textSecondary)),
          if (parcels.isNotEmpty) ...[
            const SizedBox(height: TdSpace.lg),
            TdPrimaryButton(
              label: l10n.notifyTitle,
              icon: Icons.chat_outlined,
              onPressed: () => showNotifyCustomer(context, parcels: parcels),
            ),
          ],
        ],
      ),
    );
  }
}

class _ListHeader extends StatelessWidget {
  const _ListHeader({required this.title, this.note});

  final String title;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: TdSpace.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(header: true, child: Text(title, style: text.titleLarge)),
          if (note != null)
            Text(note!, style: text.bodyMedium?.copyWith(color: TdTheme.of(context).colors.textSecondary)),
        ],
      ),
    );
  }
}

/// Só constrói as linhas que aparecem: uma rota pode ter mais de cem paradas.
class _StopList extends StatelessWidget {
  const _StopList({required this.stops});

  final List<StopView> stops;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SliverList.builder(
      itemCount: stops.length,
      itemBuilder: (context, i) {
        final stop = stops[i];
        final parcels = openParcels(stop);
        final done = stop.status == StopViewStatus.completed;
        return TdGroupedRow(
          first: i == 0,
          last: i == stops.length - 1,
          child: TdSettingsTile(
            icon: done ? Icons.check_circle_outline : Icons.place_outlined,
            title: stopTitle(l10n, stop),
            subtitle: stopPlace(l10n, stop),
            trailing: parcels.isEmpty
                ? null
                : TdIconButton(
                    icon: Icons.chat_outlined,
                    semanticLabel: l10n.notifyStop(stopTitle(l10n, stop)),
                    onPressed: () => showNotifyCustomer(context, parcels: parcels),
                  ),
          ),
        );
      },
    );
  }
}

List<StopView> _inOrder(RouteDetails route) => [...?route.stops]..sort((a, b) => (a.seq ?? 0).compareTo(b.seq ?? 0));

/// A próxima parada, dita pelo servidor; sem ela, a primeira ainda aberta.
StopView? nextStop(RouteDetails route) {
  final open = _inOrder(route).where((s) => s.status != StopViewStatus.completed);
  return open.where((s) => s.id == route.nextStopId).firstOrNull ?? open.firstOrNull;
}

/// Encomendas que ainda serão entregues nesta rota.
List<ParcelView> openParcels(StopView stop) => [
  for (final p in stop.parcels ?? const <ParcelView>[])
    if ({ParcelViewStatus.pending, ParcelViewStatus.enRoute, ParcelViewStatus.atStop}.contains(p.status)) p,
];

String stopTitle(AppLocalizations l10n, StopView stop) {
  final street = _join([stop.address?.street, stop.address?.number], ', ');
  return street.isEmpty ? l10n.routeStopNumber((stop.seq ?? 0) + 1) : street;
}

String stopPlace(AppLocalizations l10n, StopView stop) =>
    _join([stop.address?.district, stop.address?.city, l10n.routeStopParcels(stop.parcels?.length ?? 0)], ' · ');

String _join(List<String?> parts, String separator) =>
    parts.whereType<String>().where((s) => s.isNotEmpty).join(separator);
