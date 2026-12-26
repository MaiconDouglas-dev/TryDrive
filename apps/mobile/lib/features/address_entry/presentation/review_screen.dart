import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/routes.dart';
import '../../../core/api/generated/delivery_api.dart';
import '../../../core/design/design.dart';
import '../../../core/network/api_failure.dart';
import '../../../l10n/app_localizations.dart';
import '../../routes/application/home_providers.dart';
import '../../routes/presentation/home_screen.dart' show confirmDiscard;
import '../application/address_entry_controller.dart';
import '../domain/address_input.dart';
import '../domain/stop_review.dart';
import 'entry_messages.dart';
import 'line_review_sheet.dart';
import 'location_picker_screen.dart';
import 'map_surface.dart';

/// Conferência: prévia local → verificação no servidor → resultado por linha → confirmação explícita.
/// Voltar não apaga nada (o rascunho fica em memória); descartar pede confirmação.
class ReviewScreen extends ConsumerStatefulWidget {
  const ReviewScreen({super.key});

  @override
  ConsumerState<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends ConsumerState<ReviewScreen> {
  final _query = TextEditingController();
  bool _searching = false;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _closeSearch() => setState(() {
    _searching = false;
    _query.clear();
  });

  /// Há o que buscar e nada que exija a pessoa na lista completa (consulta falhou, correção pendente, lote bloqueado).
  static bool _searchable(AddressEntryState state) =>
      (state.phase == EntryPhase.reviewed || state.phase == EntryPhase.verifying) &&
      state.activeLines > 0 &&
      state.sync != BatchSync.failed &&
      state.pendingCorrection == null &&
      !state.draftLocked;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final state = ref.watch(addressEntryProvider);
    ref.listen(addressEntryProvider.select(_searchable), (_, searchable) {
      if (!searchable && _searching) {
        _closeSearch();
      }
    });
    final searching = _searching && _searchable(state);
    return PopScope(
      canPop: !searching,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _closeSearch();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: AnimatedSwitcher(
            duration: TdMotion.of(context, TdMotion.standard),
            child: searching
                ? TextField(
                    key: const ValueKey('search'),
                    controller: _query,
                    autofocus: true,
                    autocorrect: false,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: l10n.reviewSearch,
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                    ),
                    onChanged: (_) => setState(() {}),
                  )
                : Text(l10n.entryReviewTitle, key: const ValueKey('title')),
          ),
          actions: [
            if (searching)
              TdIconButton(icon: Icons.close, semanticLabel: l10n.reviewSearchClose, onPressed: _closeSearch)
            else ...[
              if (_searchable(state))
                TdIconButton(
                  icon: Icons.search,
                  semanticLabel: l10n.reviewSearch,
                  onPressed: () => setState(() => _searching = true),
                ),
              if (state.hasDraft && state.phase != EntryPhase.done && !state.recordUnreadable)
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
          ],
        ),
        body: SafeArea(
          top: false,
          child: Stack(
            children: [
              // A lista completa continua montada durante a busca: ao fechar, a posição é a mesma.
              Offstage(
                offstage: searching,
                child: ExcludeFocus(
                  excluding: searching,
                  child: ListView(
                    padding: const EdgeInsets.all(TdSpace.screen),
                    children: state.recordUnreadable
                        ? _unreadable(context, ref, state)
                        : switch (state.phase) {
                            EntryPhase.editing || EntryPhase.submitting => _preview(context, ref, state),
                            EntryPhase.verifying => _verifying(context, ref, state),
                            EntryPhase.reviewed || EntryPhase.committing => _reviewed(context, ref, state),
                            EntryPhase.done => _done(context, ref, state),
                          },
                  ),
                ),
              ),
              if (searching) ListView(padding: const EdgeInsets.all(TdSpace.screen), children: _results(l10n, state)),
            ],
          ),
        ),
      ),
    );
  }

  /// Resultado da busca. Só esconde linhas na tela: totais, ordem e grupos são os do lote inteiro.
  List<Widget> _results(AppLocalizations l10n, AddressEntryState state) {
    final active = (state.batch?.lines ?? const <LineResponse>[]).where(isActive).toList();
    final found = [
      for (final line in active)
        if (matchesSearch(line, _query.text)) line,
    ];
    final numbers = {for (final line in found) line.lineNo};
    return [
      Semantics(
        liveRegion: true,
        child: Text(
          found.isEmpty ? l10n.reviewSearchEmpty : l10n.reviewSearchCount(found.length, active.length),
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
      const SizedBox(height: TdSpace.md),
      ..._decisionStatus(l10n, state),
      if (state.failure != null) ...[
        TdInlineMessage.error(entryFailureMessage(l10n, state.failure!)),
        const SizedBox(height: TdSpace.md),
      ],
      ..._groupTiles(l10n, state, (group) => group.lineNos?.any(numbers.contains) ?? false),
      ..._lineTiles(l10n, state, found),
    ];
  }

  /// Andamento e resultado das decisões de local e parada.
  List<Widget> _decisionStatus(AppLocalizations l10n, AddressEntryState state) => [
    if (state.correcting && state.decision != null) ...[
      TdLoadingIndicator(label: l10n.reviewSaving),
      const SizedBox(height: TdSpace.md),
    ],
    if (state.decisionNotice != null && state.decisionNotice != DecisionNotice.heldDraft) ...[
      Semantics(
        liveRegion: true,
        child: state.decisionNotice == DecisionNotice.saved
            ? TdInlineMessage.info(noticeMessage(l10n, state.decisionNotice!))
            : TdInlineMessage.warning(noticeMessage(l10n, state.decisionNotice!)),
      ),
      const SizedBox(height: TdSpace.md),
    ],
  ];

  List<Widget> _groupTiles(AppLocalizations l10n, AddressEntryState state, [bool Function(StopGroup group)? where]) {
    final groups = pendingGroups(state.batch).where(where ?? (_) => true).toList();
    if (groups.isEmpty) {
      return const [];
    }
    return [
      TdGroupedSection(
        header: l10n.reviewGroupsHeader,
        children: [
          for (final group in groups)
            TdSettingsTile(
              icon: Icons.call_merge,
              title: lineTitle(l10n, groupLines(state.batch, group).first),
              subtitle: l10n.reviewGroupTile(group.lineNos!.length, group.lineNos!.join(', ')),
              onTap: state.canDecide ? () => _decideGroup(state.batch!.id!, group.lineNos!) : null,
            ),
        ],
      ),
      const SizedBox(height: TdSpace.lg),
    ];
  }

  List<Widget> _lineTiles(AppLocalizations l10n, AddressEntryState state, List<LineResponse> lines) => _lineRows(
    l10n,
    state,
    lines,
    onTap: (line) {
      final pending = needsTextReview(line) || needsLocation(line);
      // Com mapa disponível, a linha já localizada também abre o painel, para ajustar o ponto.
      final adjustable = ref.read(mapSurfaceProvider) != null && canAdjustLocation(line);
      if ((pending || adjustable) && state.canDecide) {
        return () => _resolveLine(state.batch!.id!, line);
      }
      // Corrigir ou tirar uma linha no próprio lote (sem criar outro lote).
      return state.canCorrectInBatch && state.pendingCorrection == null && !state.busy && !state.retryingLocate
          ? () => _correctLine(context, ref.read(addressEntryProvider.notifier), state, line)
          : null;
    },
  );

  Future<void> _resolveLine(String batchId, LineResponse line) async {
    final lineNo = line.lineNo!;
    final choice = await showTdBottomSheet<LineChoice>(
      context,
      builder: (_) => LineReviewSheet(batchId: batchId, lineNo: lineNo),
    );
    if (!mounted || choice == null || ref.read(addressEntryProvider).batch?.id != batchId) {
      return;
    }
    final entry = ref.read(addressEntryProvider.notifier);
    switch (choice) {
      case LineAccepted():
        await entry.acceptLine(lineNo);
      case LineLocated(:final candidate):
        await entry.chooseCandidate(lineNo, candidate);
      case LineAdjust():
        await _adjustPoint(batchId, lineNo);
      case LineRetryLocate():
        await entry.retryGeocoding();
      case LineRemoved():
        await entry.correctLine(lineNo, '');
      case LineEdit():
        await _correctLine(context, entry, ref.read(addressEntryProvider), line);
    }
  }

  Future<void> _adjustPoint(String batchId, int lineNo) async {
    final entry = ref.read(addressEntryProvider.notifier);
    final surface = ref.read(mapSurfaceProvider);
    final request = entry.startPoint(lineNo);
    if (surface == null || request == null) {
      return;
    }
    final point = await Navigator.of(context).push(
      LocationPickerScreen.route(context, LocationPickerScreen(surface: surface, batchId: batchId, line: request.line)),
    );
    if (mounted && point != null) {
      await entry.placePoint(request, point);
    }
  }

  Future<void> _decideGroup(String batchId, List<int> lineNos) async {
    final choice = await showTdBottomSheet<GroupChoice>(
      context,
      builder: (_) => GroupReviewSheet(batchId: batchId, lineNos: lineNos),
    );
    if (!mounted || choice == null || ref.read(addressEntryProvider).batch?.id != batchId) {
      return;
    }
    final entry = ref.read(addressEntryProvider.notifier);
    final separate = choice.separate;
    await (separate == null ? entry.confirmGroup(lineNos) : entry.separateLine(separate));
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
      ..._lineRows(l10n, state, lines),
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
      if (!empty)
        Text(l10n.entrySummary(parcels, stops, pendingCount(batch)), style: Theme.of(context).textTheme.titleMedium),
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
          TdInlineMessage.warning(
            state.decisionNotice == DecisionNotice.heldDraft ? l10n.entryHeldDraft : l10n.entryBatchChanged,
          ),
          const SizedBox(height: TdSpace.sm),
          TdSecondaryButton(
            label: l10n.entryBatchReviewed,
            icon: Icons.fact_check_outlined,
            onPressed: checking ? null : entry.acknowledgeReview,
          ),
          const SizedBox(height: TdSpace.md),
        ],
      ],
      ..._decisionStatus(l10n, state),
      if (empty) ...[
        // Lote sem encomenda ativa: nada a confirmar (CTO REVIEW 012, A2).
        TdInlineMessage.info(l10n.entryEmptyBatch),
        const SizedBox(height: TdSpace.md),
        TdPrimaryButton(
          label: l10n.entryAddAddresses,
          icon: Icons.add,
          onPressed: committing || state.draftLocked ? null : () => context.pushReplacement(AppRoutes.entryPaste),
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
      ..._groupTiles(l10n, state),
      ..._lineTiles(l10n, state, lines),
      const SizedBox(height: TdSpace.lg),
      if (failed) ...[
        TdSecondaryButton(
          label: l10n.entryRetryLocate,
          icon: Icons.refresh,
          loading: state.retryingLocate,
          onPressed: committing || state.draftLocked || state.retryingLocate || state.correcting
              ? null
              : entry.retryGeocoding,
        ),
        const SizedBox(height: TdSpace.sm),
      ],
      if (ready) ...[_ConfirmSection(committing: committing), const SizedBox(height: TdSpace.sm)],
      if (!empty) ...[
        TdTextButton(
          label: l10n.entryFixInText,
          onPressed: committing || state.draftLocked ? null : () => context.pushReplacement(AppRoutes.entryPaste),
        ),
        if (lines.any(_decided))
          Text(
            l10n.reviewTextResetsChoices,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
      ],
    ];
  }

  /// Há uma confirmação anterior que o app não consegue ler: não dá para perguntar por ela, só ver as rotas e descartar.
  List<Widget> _unreadable(BuildContext context, WidgetRef ref, AddressEntryState state) {
    final l10n = AppLocalizations.of(context);
    return [
      Semantics(liveRegion: true, child: TdInlineMessage.warning(l10n.entryRecordUnreadable)),
      const SizedBox(height: TdSpace.md),
      if (state.decisionNotice == DecisionNotice.recordNotErased) ...[
        TdInlineMessage.error(l10n.entryRecordNotErased),
        const SizedBox(height: TdSpace.md),
      ],
      TdPrimaryButton(
        label: l10n.entryRecordSeeRoutes,
        icon: Icons.route_outlined,
        onPressed: () {
          ref.invalidate(todayRoutesProvider);
          context.go(AppRoutes.home);
        },
      ),
      const SizedBox(height: TdSpace.sm),
      TdSecondaryButton(
        label: l10n.entryRecordDiscard,
        icon: Icons.delete_outline,
        onPressed: () async {
          final ok = await showTdConfirmDialog(
            context,
            title: l10n.entryRecordDiscardTitle,
            message: l10n.entryRecordDiscardBody,
            confirmLabel: l10n.entryDiscardConfirm,
            cancelLabel: l10n.commonCancel,
            destructive: true,
          );
          if (ok) {
            await ref.read(addressEntryProvider.notifier).discardRecord();
          }
        },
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
              ? state.restoredDoubt
                    ? l10n.entryCommitRestored
                    : l10n.entryCommitUncertain
              : linked.name == null
              ? l10n.entryLinkedUnnamed
              : l10n.entryLinked(linked.name!),
        ),
      ),
      const SizedBox(height: TdSpace.md),
      if (state.restoredDoubt && state.failure != null) ...[
        TdInlineMessage.error(
          state.failure is NotFoundFailure ? l10n.entryCommitBatchGone : entryFailureMessage(l10n, state.failure!),
        ),
        const SizedBox(height: TdSpace.md),
      ],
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
      ..._lineRows(l10n, state, lines),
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
                  onTap: committing || state.draftLocked || route.id == null
                      ? null
                      : () => entry.chooseExisting(route.id!),
                ),
              TdChoiceTile(
                title: l10n.entryTargetNew,
                selected: selectedNew,
                onTap: committing || state.draftLocked ? null : () => entry.chooseNew(day),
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

/// A pessoa já decidiu algo nesta linha que um texto novo apagaria.
bool _decided(LineResponse line) =>
    isActive(line) &&
    (line.resolution == LineResponseResolution.accepted ||
        line.groupConfirmed == true ||
        line.standalone == true ||
        line.geo?.location?.source == LocationSource.candidate ||
        line.geo?.location?.source == LocationSource.manual);

/// Resultado por linha: o que o servidor reconheceu, onde localizou e o que falta. Só números e textos fixos vêm do
/// servidor; o endereço mostrado é o do próprio usuário. As linhas retiradas ficam no fim, só para leitura.
List<Widget> _lineRows(
  AppLocalizations l10n,
  AddressEntryState state,
  List<LineResponse> lines, {
  VoidCallback? Function(LineResponse line)? onTap,
}) {
  final groupOf = <int, StopGroup>{
    for (final group in state.batch?.stopGroups ?? const <StopGroup>[])
      for (final no in group.lineNos ?? const <int>[]) no: group,
  };
  String details(LineResponse line) {
    final group = groupOf[line.lineNo];
    final members = group?.lineNos?.length ?? 1;
    return [
      linePlace(l10n, line),
      ?geoMessage(l10n, line.geo?.status),
      for (final issue in line.issues ?? const <Issue>[]) issueMessage(l10n, issue.code),
      if (state.snapFlagged(line) || (line.geo?.reasons?.contains('SNAP_FLAG') ?? false)) l10n.reasonSnapFlag,
      if (line.standalone == true)
        l10n.reviewStandalone
      else if (members > 1)
        group!.basis == 'NEEDS_CONFIRMATION' ? l10n.reviewWaitingGroup : l10n.reviewSameStop(members - 1),
    ].join('\n');
  }

  final active = lines.where(isActive).toList();
  final removed = lines.where((l) => !isActive(l)).toList();
  return [
    for (final (i, line) in active.indexed)
      TdGroupedRow(
        first: i == 0,
        last: i == active.length - 1,
        child: TdSettingsTile(
          icon: _lineIcon(line),
          title: lineTitle(l10n, line),
          subtitle: details(line),
          onTap: onTap?.call(line),
        ),
      ),
    if (removed.isNotEmpty) ...[
      const SizedBox(height: TdSpace.lg),
      TdGroupedSection(
        header: l10n.reviewRemovedHeader,
        children: [
          for (final line in removed)
            TdSettingsTile(
              icon: Icons.remove_circle_outline,
              title: lineTitle(l10n, line),
              subtitle: linePlace(l10n, line),
            ),
        ],
      ),
    ],
  ];
}

IconData _lineIcon(LineResponse line) {
  if (line.status == LineResponseStatus.needsReview) {
    return Icons.error_outline;
  }
  return switch (line.geo?.status) {
    GeoStatus.located || GeoStatus.manual => Icons.check_circle_outline,
    GeoStatus.pending || GeoStatus.processing => Icons.hourglass_empty,
    GeoStatus.ignored => Icons.remove_circle_outline,
    _ => Icons.help_outline,
  };
}
