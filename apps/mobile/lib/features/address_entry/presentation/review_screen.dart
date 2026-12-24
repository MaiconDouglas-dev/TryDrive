import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/routes.dart';
import '../../../core/api/generated/delivery_api.dart';
import '../../../core/design/design.dart';
import '../../../l10n/app_localizations.dart';
import '../../routes/application/home_providers.dart';
import '../../routes/presentation/home_screen.dart' show confirmDiscard;
import '../application/address_entry_controller.dart';
import '../domain/address_input.dart';
import 'entry_messages.dart';

/// Conferência: prévia local → verificação no servidor → resultado por linha → confirmação explícita.
/// Voltar não apaga nada (o rascunho fica em memória); descartar pede confirmação.
class ReviewScreen extends ConsumerWidget {
  const ReviewScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final state = ref.watch(addressEntryProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.entryReviewTitle),
        actions: [
          if (state.hasDraft && state.phase != EntryPhase.done)
            TdIconButton(
              icon: Icons.delete_outline,
              semanticLabel: l10n.homeDraftDiscard,
              onPressed: state.busy
                  ? null
                  : () async {
                      if (await confirmDiscard(context, ref) && context.mounted) {
                        context.go(AppRoutes.home);
                      }
                    },
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(TdSpace.screen),
          children: switch (state.phase) {
            EntryPhase.editing || EntryPhase.submitting => _preview(context, ref, state),
            EntryPhase.verifying => _verifying(context, ref, state),
            EntryPhase.reviewed || EntryPhase.committing => _reviewed(context, ref, state),
            EntryPhase.done => _done(context, ref, state),
          },
        ),
      ),
    );
  }

  List<Widget> _preview(BuildContext context, WidgetRef ref, AddressEntryState state) {
    final l10n = AppLocalizations.of(context);
    final preview = state.preview;
    final entry = ref.read(addressEntryProvider.notifier);
    final submitting = state.phase == EntryPhase.submitting;
    if (preview.isEmpty) {
      return [
        TdInlineMessage.info(l10n.entryEmpty),
        const SizedBox(height: TdSpace.xl),
        ..._editActions(context, l10n),
      ];
    }
    return [
      Text(l10n.entryPreviewHint, style: Theme.of(context).textTheme.bodyLarge),
      const SizedBox(height: TdSpace.md),
      if (state.failure != null) ...[
        TdInlineMessage.error(entryFailureMessage(l10n, state.failure!)),
        const SizedBox(height: TdSpace.md),
      ],
      if (preview.tooManyLines) ...[
        TdInlineMessage.error(l10n.entryTooManyLines(preview.count, ImportLimits.maxLines)),
        const SizedBox(height: TdSpace.md),
      ],
      if (preview.tooManyChars) ...[
        TdInlineMessage.error(l10n.entryTooManyChars(ImportLimits.maxChars)),
        const SizedBox(height: TdSpace.md),
      ],
      TdGroupedSection(
        header: l10n.entryPasteCount(preview.count),
        children: [
          for (final (i, line) in preview.lines.indexed)
            TdSettingsTile(
              title: line.text,
              subtitle: line.tooLong
                  ? l10n.entryLineTooLong(ImportLimits.maxLineChars)
                  : line.duplicateOf != null
                  ? l10n.entryLineDuplicate(line.duplicateOf! + 1)
                  : null,
              icon: line.tooLong
                  ? Icons.error_outline
                  : line.duplicateOf != null
                  ? Icons.content_copy_outlined
                  : Icons.place_outlined,
              onTap: submitting ? null : () => _editLine(context, entry, i, line.text),
            ),
        ],
      ),
      const SizedBox(height: TdSpace.lg),
      ..._editActions(context, l10n, enabled: !submitting),
      const SizedBox(height: TdSpace.xl),
      TdInlineMessage.info(l10n.entryPrivacyNote),
      const SizedBox(height: TdSpace.md),
      TdPrimaryButton(
        label: l10n.entryVerify,
        icon: Icons.travel_explore,
        loading: submitting,
        onPressed: preview.canSubmit ? entry.submit : null,
      ),
    ];
  }

  List<Widget> _editActions(BuildContext context, AppLocalizations l10n, {bool enabled = true}) => [
    TdSecondaryButton(
      label: l10n.entryAddMore,
      icon: Icons.add,
      onPressed: enabled ? () => context.pushReplacement(AppRoutes.entryForm) : null,
    ),
    const SizedBox(height: TdSpace.sm),
    TdSecondaryButton(
      label: l10n.homeReadLabel,
      icon: Icons.document_scanner_outlined,
      onPressed: enabled ? () => context.pushReplacement(AppRoutes.entryLabel) : null,
    ),
    const SizedBox(height: TdSpace.xs),
    TdTextButton(
      label: l10n.entryEditText,
      onPressed: enabled ? () => context.pushReplacement(AppRoutes.entryPaste) : null,
    ),
  ];

  List<Widget> _verifying(BuildContext context, WidgetRef ref, AddressEntryState state) {
    final l10n = AppLocalizations.of(context);
    final lines = state.batch?.lines ?? const <LineResponse>[];
    final done = lines.where((l) => l.geo?.status != GeoStatus.pending && l.geo?.status != GeoStatus.processing);
    final entry = ref.read(addressEntryProvider.notifier);
    return [
      if (!state.stalled)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: TdSpace.lg),
          child: TdLoadingIndicator(label: l10n.entryVerifying),
        ),
      Semantics(
        liveRegion: true,
        child: Text(
          l10n.entryVerifyingProgress(done.length, lines.length),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyLarge,
        ),
      ),
      if (state.failure != null) ...[
        const SizedBox(height: TdSpace.md),
        TdInlineMessage.warning(entryFailureMessage(l10n, state.failure!)),
      ],
      if (state.stalled) ...[
        const SizedBox(height: TdSpace.md),
        TdInlineMessage.warning(l10n.entryStalled),
        const SizedBox(height: TdSpace.md),
        TdSecondaryButton(label: l10n.entryCheckAgain, icon: Icons.refresh, onPressed: entry.refresh),
      ],
      const SizedBox(height: TdSpace.xl),
      _LineResults(lines: lines),
    ];
  }

  List<Widget> _reviewed(BuildContext context, WidgetRef ref, AddressEntryState state) {
    final l10n = AppLocalizations.of(context);
    final batch = state.batch!;
    final lines = batch.lines ?? const <LineResponse>[];
    final empty = state.activeLines == 0;
    final ready = batch.readyToCommit == true && !empty;
    final blockers = batch.blockers ?? const <String>[];
    final failed = lines.any((l) => l.geo?.status == GeoStatus.failed);
    final entry = ref.read(addressEntryProvider.notifier);
    final committing = state.phase == EntryPhase.committing;
    final parcels = lines.where((l) => l.resolution != LineResponseResolution.ignored).length;
    // stats.stops inclui as linhas sem grupo (paradas individuais); stopGroups não.
    final stops = batch.stats?.stops ?? batch.stopGroups?.length ?? 0;
    final checking = state.sync == BatchSync.checking || state.correcting;
    final pending = state.pendingCorrection;
    if (state.commitLocked && !committing) {
      return _locked(context, l10n, entry, state, lines);
    }
    return [
      if (!empty) Text(l10n.entrySummary(lines.length, stops, parcels), style: Theme.of(context).textTheme.titleMedium),
      if (!empty) const SizedBox(height: TdSpace.md),
      // Conferência do lote depois de uma resposta perdida (CTO REVIEW 012, A1).
      if (checking && state.sync == BatchSync.checking) ...[
        TdLoadingIndicator(label: l10n.entryBatchChecking),
        const SizedBox(height: TdSpace.md),
      ] else if (state.sync == BatchSync.failed) ...[
        TdInlineMessage.warning(l10n.entryBatchCheckFailed),
        const SizedBox(height: TdSpace.sm),
        TdSecondaryButton(label: l10n.entryBatchCheckAgain, icon: Icons.refresh, onPressed: entry.resyncBatch),
        const SizedBox(height: TdSpace.md),
      ] else ...[
        if (pending != null) ...[
          TdInlineMessage.warning(_pendingMessage(l10n, state, pending)),
          if (pending.status != PendingStatus.notSaved) ...[
            const SizedBox(height: TdSpace.xs),
            Text(_pendingDetail(l10n, state, pending), style: Theme.of(context).textTheme.bodyMedium),
          ],
          const SizedBox(height: TdSpace.sm),
          TdSecondaryButton(
            label: pending.status == PendingStatus.notSaved ? l10n.entryCorrectionRetry : l10n.entryConflictUseMine,
            icon: Icons.refresh,
            onPressed: checking ? null : entry.retryPendingCorrection,
          ),
          const SizedBox(height: TdSpace.xs),
          TdTextButton(
            label: pending.status == PendingStatus.notSaved
                ? l10n.entryCorrectionDiscard
                : l10n.entryConflictKeepServer,
            onPressed: checking ? null : entry.discardPendingCorrection,
          ),
          const SizedBox(height: TdSpace.md),
        ],
        if (pending == null && state.reviewAgain && !empty) ...[
          TdInlineMessage.warning(l10n.entryBatchChanged),
          const SizedBox(height: TdSpace.sm),
          TdSecondaryButton(
            label: l10n.entryBatchReviewed,
            icon: Icons.fact_check_outlined,
            onPressed: checking ? null : entry.acknowledgeReview,
          ),
          const SizedBox(height: TdSpace.md),
        ],
      ],
      if (empty) ...[
        // Lote sem encomenda ativa: nada a confirmar (CTO REVIEW 012, A2).
        TdInlineMessage.info(l10n.entryEmptyBatch),
        const SizedBox(height: TdSpace.md),
        TdPrimaryButton(
          label: l10n.entryAddAddresses,
          icon: Icons.add,
          onPressed: committing ? null : () => context.pushReplacement(AppRoutes.entryPaste),
        ),
      ] else if (ready)
        TdInlineMessage.success(l10n.entryReadyTitle)
      else ...[
        TdInlineMessage.warning(l10n.entryBlockedTitle),
        const SizedBox(height: TdSpace.xs),
        for (final code in blockers.isEmpty ? const ['IMPORT_NOT_READY'] : blockers)
          Padding(
            padding: const EdgeInsets.only(top: TdSpace.xs),
            child: Text('• ${blockerMessage(l10n, code)}', style: Theme.of(context).textTheme.bodyMedium),
          ),
        const SizedBox(height: TdSpace.xs),
        Text(l10n.entryBlockedBody, style: Theme.of(context).textTheme.bodyMedium),
      ],
      if (state.failure != null) ...[
        const SizedBox(height: TdSpace.md),
        TdInlineMessage.error(entryFailureMessage(l10n, state.failure!)),
      ],
      if (state.createUncertain) ...[
        const SizedBox(height: TdSpace.sm),
        TdInlineMessage.warning(l10n.entryCreateUncertain),
      ],
      const SizedBox(height: TdSpace.lg),
      _LineResults(
        lines: lines,
        // Corrigir ou tirar uma linha no próprio lote (sem criar outro lote).
        onTap: state.canCorrectInBatch && pending == null && !state.busy && !state.retryingLocate
            ? (line) => _correctLine(context, entry, state, line)
            : null,
      ),
      const SizedBox(height: TdSpace.lg),
      if (failed) ...[
        TdSecondaryButton(
          label: l10n.entryRetryLocate,
          icon: Icons.refresh,
          loading: state.retryingLocate,
          onPressed: committing || state.retryingLocate || state.correcting ? null : entry.retryGeocoding,
        ),
        const SizedBox(height: TdSpace.sm),
      ],
      if (ready) ...[_ConfirmSection(committing: committing), const SizedBox(height: TdSpace.sm)],
      if (empty)
        const SizedBox.shrink()
      else if (!ready)
        TdPrimaryButton(
          label: l10n.entryFixInText,
          icon: Icons.edit_note,
          onPressed: committing ? null : () => context.pushReplacement(AppRoutes.entryPaste),
        )
      else
        TdTextButton(
          label: l10n.entryFixInText,
          onPressed: committing ? null : () => context.pushReplacement(AppRoutes.entryPaste),
        ),
    ];
  }

  /// O lote pode já estar numa rota: as linhas ficam só para leitura até o servidor responder (CTO REVIEW 013-R1).
  List<Widget> _locked(
    BuildContext context,
    AppLocalizations l10n,
    AddressEntryController entry,
    AddressEntryState state,
    List<LineResponse> lines,
  ) {
    final linked = state.linkedRoute;
    return [
      Semantics(
        liveRegion: true,
        child: TdInlineMessage.warning(
          linked == null
              ? l10n.entryCommitUncertain
              : linked.name == null
              ? l10n.entryLinkedUnnamed
              : l10n.entryLinked(linked.name!),
        ),
      ),
      const SizedBox(height: TdSpace.md),
      if (linked == null)
        TdPrimaryButton(
          label: l10n.entryBatchCheckAgain,
          icon: Icons.refresh,
          loading: state.sync == BatchSync.checking,
          onPressed: state.busy ? null : entry.checkCommit,
        )
      else
        TdPrimaryButton(
          label: l10n.entryLinkedClose,
          onPressed: () {
            entry.finish();
            context.go(AppRoutes.home);
          },
        ),
      const SizedBox(height: TdSpace.lg),
      _LineResults(lines: lines),
    ];
  }

  List<Widget> _done(BuildContext context, WidgetRef ref, AddressEntryState state) {
    final l10n = AppLocalizations.of(context);
    final outcome = state.outcome!;
    return [
      Semantics(
        liveRegion: true,
        child: TdInlineMessage.success(l10n.entryAddedToRoute(outcome.parcels, outcome.routeName ?? '')),
      ),
      const SizedBox(height: TdSpace.xl),
      TdPrimaryButton(
        label: l10n.entryDoneBack,
        onPressed: () {
          ref.read(addressEntryProvider.notifier).finish();
          context.go(AppRoutes.home);
        },
      ),
    ];
  }

  /// Correção no mesmo lote: o diálogo abre com o texto do rascunho daquela linha.
  Future<void> _correctLine(
    BuildContext context,
    AddressEntryController entry,
    AddressEntryState state,
    LineResponse line,
  ) async {
    final lineNo = line.lineNo;
    final index = lineNo == null ? -1 : state.lineNos!.indexOf(lineNo);
    final draft = state.preview.lines;
    if (index < 0 || index >= draft.length) {
      return;
    }
    final result = await showAdaptiveDialog<String>(
      context: context,
      builder: (context) => _EditLineDialog(text: draft[index].text),
    );
    if (result != null) {
      await entry.correctLine(lineNo!, result);
    }
  }

  Future<void> _editLine(BuildContext context, AddressEntryController entry, int index, String text) async {
    final result = await showAdaptiveDialog<String>(
      context: context,
      builder: (context) => _EditLineDialog(text: text),
    );
    if (result != null) {
      entry.replaceLine(index, result);
    }
  }
}

/// Corrige ou remove uma linha. O controlador vive com o diálogo (inclusive na animação de saída).
/// Devolve o texto novo, '' para remover ou null para cancelar.
class _EditLineDialog extends StatefulWidget {
  const _EditLineDialog({required this.text});

  final String text;

  @override
  State<_EditLineDialog> createState() => _EditLineDialogState();
}

class _EditLineDialogState extends State<_EditLineDialog> {
  late final _controller = TextEditingController(text: widget.text);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog.adaptive(
      title: Text(l10n.entryEditLine),
      content: Material(
        type: MaterialType.transparency,
        child: TdTextField(label: l10n.entryPasteLabel, controller: _controller, minLines: 2, maxLines: 6),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(''), child: Text(l10n.entryRemoveLine)),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l10n.commonCancel)),
        TextButton(onPressed: () => Navigator.of(context).pop(_controller.text), child: Text(l10n.commonSave)),
      ],
    );
  }
}

/// Destino e confirmação (CTO REVIEW 011-R1, item 2). O destino confirmado é sempre o que está marcado na tela:
/// sem a lista do dia (carregando ou com erro) não há confirmação; um destino que deixou de valer (rota arquivada,
/// outro dia) pede nova escolha, sem troca silenciosa.
class _ConfirmSection extends ConsumerWidget {
  const _ConfirmSection({required this.committing});

  final bool committing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final state = ref.watch(addressEntryProvider);
    final entry = ref.read(addressEntryProvider.notifier);
    final routesValue = ref.watch(todayRoutesProvider);
    final day = ref.watch(localDayProvider);
    final routes = routesValue.value ?? const <RouteSummary>[];
    final listReady = routesValue.hasValue && !routesValue.hasError && !routesValue.isLoading;
    final explicit = state.target;
    final stale = switch (explicit) {
      ExistingRouteTarget(:final routeId) => listReady && !routes.any((r) => r.id == routeId),
      NewRouteTarget(day: final chosenDay) => chosenDay != day,
      null => false,
    };
    // Sem escolha explícita: lista vazia = rota nova; uma rota só = ela (ambas aparecem marcadas antes do toque).
    // Depois que um destino deixou de valer, nada é marcado sozinho (CTO REVIEW 012, A2).
    final invalidated = state.targetInvalidated;
    final String? selectedId;
    final bool selectedNew;
    if (explicit != null) {
      selectedId = !stale && explicit is ExistingRouteTarget ? explicit.routeId : null;
      selectedNew = !stale && explicit is NewRouteTarget;
    } else if (invalidated) {
      selectedId = null;
      selectedNew = false;
    } else {
      selectedId = listReady && routes.length == 1 ? routes.single.id : null;
      selectedNew = listReady && routes.isEmpty;
    }
    final canConfirm =
        (listReady || committing) && !stale && (selectedId != null || selectedNew) && (state.confirmable || committing);
    final createNew = selectedNew || (selectedId == null && routes.isEmpty);
    final showChoices = routes.isNotEmpty || stale || (invalidated && listReady);

    void confirm() {
      if (explicit == null) {
        // Grava como escolha o que está marcado na tela antes de confirmar.
        selectedNew ? entry.chooseNew(day) : entry.chooseExisting(selectedId!);
      }
      entry.confirm(day);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (routesValue.hasError && !routesValue.isLoading && !committing) ...[
          TdInlineMessage.warning(l10n.entryRoutesUnavailable),
          const SizedBox(height: TdSpace.sm),
          TdSecondaryButton(
            label: l10n.commonRetry,
            icon: Icons.refresh,
            onPressed: () => ref.invalidate(todayRoutesProvider),
          ),
          const SizedBox(height: TdSpace.lg),
        ] else if (!listReady && !committing) ...[
          TdLoadingIndicator(label: l10n.entryRoutesLoading),
          const SizedBox(height: TdSpace.lg),
        ],
        if (showChoices) ...[
          TdGroupedSection(
            header: l10n.entryTargetLabel,
            children: [
              for (final route in routes)
                TdChoiceTile(
                  title: route.name ?? '',
                  subtitle: routeSubtitleShort(l10n, route),
                  selected: selectedId == route.id,
                  onTap: committing || route.id == null ? null : () => entry.chooseExisting(route.id!),
                ),
              TdChoiceTile(
                title: l10n.entryTargetNew,
                selected: selectedNew,
                onTap: committing ? null : () => entry.chooseNew(day),
              ),
            ],
          ),
          const SizedBox(height: TdSpace.lg),
        ] else if (listReady && routes.isEmpty) ...[
          TdInlineMessage.info(l10n.entryNoRouteToday),
          const SizedBox(height: TdSpace.md),
        ],
        if (stale || (invalidated && explicit == null && state.failure == null)) ...[
          TdInlineMessage.warning(l10n.entryTargetGone),
          const SizedBox(height: TdSpace.md),
        ] else if (listReady && selectedId == null && !selectedNew) ...[
          TdInlineMessage.info(l10n.entryNeedsRouteChoice),
          const SizedBox(height: TdSpace.md),
        ],
        TdPrimaryButton(
          label: createNew ? l10n.entryConfirmNew : l10n.entryConfirmExisting,
          icon: Icons.check,
          loading: committing,
          onPressed: canConfirm && !committing ? confirm : null,
        ),
      ],
    );
  }
}

/// Posição (1, 2, …) da linha [lineNo] no rascunho, como a pessoa a vê; o próprio número quando não há correspondência.
String _pendingMessage(AppLocalizations l10n, AddressEntryState state, PendingCorrection pending) {
  final line = _position(state, pending.lineNo);
  return pending.status == PendingStatus.notSaved ? l10n.entryCorrectionNotSaved(line) : l10n.entryConflictTitle(line);
}

/// Os dois conteúdos, para a pessoa comparar antes de decidir.
String _pendingDetail(AppLocalizations l10n, AddressEntryState state, PendingCorrection pending) {
  if (pending.status == PendingStatus.removedOnServer) {
    return l10n.entryConflictRemoved(_position(state, pending.lineNo), pending.text);
  }
  return pending.text.isEmpty
      ? l10n.entryConflictMineRemoves(pending.serverAddress)
      : l10n.entryConflictBoth(pending.serverAddress, pending.text);
}

int _position(AddressEntryState state, int lineNo) {
  final i = state.lineNos?.indexOf(lineNo) ?? -1;
  return i >= 0 ? i + 1 : lineNo;
}

String routeSubtitleShort(AppLocalizations l10n, RouteSummary route) {
  final p = route.progress;
  return l10n.homeRouteProgress(p?.stops ?? 0, p?.parcels ?? 0, p?.delivered ?? 0);
}

/// Resultado por linha: o que o servidor reconheceu, onde localizou e o que falta. Só números e textos fixos vêm do
/// servidor; o endereço mostrado é o do próprio usuário.
class _LineResults extends StatelessWidget {
  const _LineResults({required this.lines, this.onTap});

  final List<LineResponse> lines;

  /// Toque numa linha para corrigi-la no mesmo lote (null: só leitura).
  final void Function(LineResponse line)? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // Linhas tiradas da rota continuam no lote do servidor, mas saem da conferência.
    final shown = [
      for (final line in lines)
        if (line.resolution != LineResponseResolution.ignored) line,
    ];
    if (shown.isEmpty) {
      return const SizedBox.shrink();
    }
    return TdGroupedSection(
      children: [
        for (final line in shown)
          TdSettingsTile(
            icon: _icon(line),
            title: _title(l10n, line),
            subtitle: _details(l10n, line),
            onTap: onTap == null ? null : () => onTap!(line),
          ),
      ],
    );
  }

  static IconData _icon(LineResponse line) {
    final status = line.geo?.status;
    if (line.status == LineResponseStatus.needsReview) {
      return Icons.error_outline;
    }
    return switch (status) {
      GeoStatus.located || GeoStatus.manual => Icons.check_circle_outline,
      GeoStatus.pending || GeoStatus.processing => Icons.hourglass_empty,
      GeoStatus.ignored => Icons.remove_circle_outline,
      _ => Icons.help_outline,
    };
  }

  static String _title(AppLocalizations l10n, LineResponse line) {
    final f = line.fields;
    final street = [f?.street, f?.number].whereType<String>().where((s) => s.isNotEmpty).join(', ');
    return street.isEmpty ? (line.raw ?? l10n.entryLineLabel(line.lineNo ?? 0)) : street;
  }

  static String _details(AppLocalizations l10n, LineResponse line) {
    final f = line.fields;
    final cityUf = [f?.city, f?.state].whereType<String>().where((s) => s.isNotEmpty).join('/');
    final parts = <String>[
      l10n.entryLineLabel(line.lineNo ?? 0),
      for (final v in [f?.complement, f?.district, cityUf, f?.postalCode, f?.parcelId])
        if (v != null && v.isNotEmpty) v,
    ];
    final geo = geoMessage(l10n, line.geo?.status);
    final issues = [for (final issue in line.issues ?? const <Issue>[]) issueMessage(l10n, issue.code)];
    return [parts.join(' · '), ?geo, ...issues].join('\n');
  }
}
