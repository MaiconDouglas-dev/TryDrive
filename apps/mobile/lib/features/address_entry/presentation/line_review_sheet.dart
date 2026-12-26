import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api/generated/delivery_api.dart';
import '../../../core/design/design.dart';
import '../../../l10n/app_localizations.dart';
import '../application/address_entry_controller.dart';
import '../domain/stop_review.dart';
import 'entry_messages.dart';
import 'location_picker_screen.dart';

/// O que a pessoa decidiu no painel de uma linha. Quem executa é a tela, depois que o painel fecha.
sealed class LineChoice {
  const LineChoice();
}

final class LineAccepted extends LineChoice {
  const LineAccepted();
}

final class LineLocated extends LineChoice {
  const LineLocated(this.candidate);

  final CandidateView candidate;
}

final class LineAdjust extends LineChoice {
  const LineAdjust();
}

final class LineRetryLocate extends LineChoice {
  const LineRetryLocate();
}

final class LineEdit extends LineChoice {
  const LineEdit();
}

final class LineRemoved extends LineChoice {
  const LineRemoved();
}

/// O que a pessoa decidiu no painel de um grupo: confirmar todos ([separate] nulo) ou separar uma linha.
class GroupChoice {
  const GroupChoice({this.separate});

  final int? separate;
}

/// Pendências de uma linha: primeiro o texto, depois o local (CTO REVIEW 014-A). Nada vem escolhido.
class LineReviewSheet extends ConsumerStatefulWidget {
  const LineReviewSheet({required this.batchId, required this.lineNo, super.key});

  final String batchId;
  final int lineNo;

  @override
  ConsumerState<LineReviewSheet> createState() => _LineReviewSheetState();
}

class _LineReviewSheetState extends ConsumerState<LineReviewSheet> {
  int? _rank;

  @override
  Widget build(BuildContext context) {
    _closeWhenGone(context, ref, widget.batchId);
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final state = ref.watch(addressEntryProvider);
    final line = state.batch?.id == widget.batchId ? lineOf(state.batch, widget.lineNo) : null;
    if (line == null) {
      return const SizedBox.shrink();
    }
    void choose(LineChoice choice) => Navigator.of(context).pop(choice);
    final textPending = needsTextReview(line);
    final locationPending = needsLocation(line);
    final canCorrect = state.canCorrectInBatch;
    return _SheetBody(
      title: lineTitle(l10n, line),
      subtitle: linePlace(l10n, line),
      children: [
        if (textPending) ...[
          _Heading(l10n.reviewTextHeading),
          for (final issue in line.issues ?? const <Issue>[])
            Padding(
              padding: const EdgeInsets.only(bottom: TdSpace.xs),
              child: Text('• ${issueMessage(l10n, issue.code)}', style: text.bodyLarge),
            ),
          const SizedBox(height: TdSpace.xs),
          if (canAcceptAsIs(line)) ...[
            Text(l10n.reviewAcceptHint, style: text.bodyMedium),
            const SizedBox(height: TdSpace.sm),
            TdSecondaryButton(
              label: l10n.reviewAccept,
              icon: Icons.check,
              onPressed: () => choose(const LineAccepted()),
            ),
          ] else
            Text(l10n.reviewCannotAccept, style: text.bodyMedium),
          const SizedBox(height: TdSpace.lg),
        ],
        if (locationPending) ...[
          _Heading(l10n.reviewLocationHeading),
          ..._location(l10n, text, line, choose),
          const SizedBox(height: TdSpace.lg),
        ],
        if (ref.watch(mapSurfaceProvider) != null && canAdjustLocation(line)) ...[
          TdSecondaryButton(
            label: l10n.reviewAdjust,
            icon: Icons.map_outlined,
            onPressed: () => choose(const LineAdjust()),
          ),
          const SizedBox(height: TdSpace.sm),
        ],
        if (canCorrect) ...[
          TdSecondaryButton(
            label: l10n.reviewCorrect,
            icon: Icons.edit_outlined,
            onPressed: () => choose(const LineEdit()),
          ),
          const SizedBox(height: TdSpace.xs),
          TdTextButton(label: l10n.reviewRemove, onPressed: () => choose(const LineRemoved())),
        ] else
          Text(l10n.reviewCorrectInText, style: text.bodyMedium),
      ],
    );
  }

  List<Widget> _location(
    AppLocalizations l10n,
    TextTheme text,
    LineResponse line,
    void Function(LineChoice choice) choose,
  ) {
    final candidates = line.geo?.candidates ?? const <CandidateView>[];
    final options = [for (final c in candidates) candidateText(l10n, c)];
    // Duas opções com os mesmos dados, ou sem nenhum dado, não dão base para escolher.
    bool usable(int i) => options[i].known && options.where((o) => o == options[i]).length == 1;
    final anyUsable = [for (var i = 0; i < options.length; i++) i].any(usable);
    final chosen = candidates.where((c) => c.rank != null && c.rank == _rank).firstOrNull;
    return [
      Text(locationHelp(l10n, line), style: text.bodyMedium),
      if (line.geo?.reasons?.contains('SNAP_FAR') ?? false) ...[
        const SizedBox(height: TdSpace.xs),
        Text(l10n.reasonSnapFar, style: text.bodyMedium),
      ],
      if (candidates.isNotEmpty) ...[
        const SizedBox(height: TdSpace.sm),
        TdGroupedSection(
          children: [
            for (final (i, candidate) in candidates.indexed)
              TdChoiceTile(
                title: options[i].title,
                subtitle: options[i].details,
                selected: candidate.rank != null && candidate.rank == _rank,
                onTap: usable(i) && candidate.rank != null ? () => setState(() => _rank = candidate.rank) : null,
              ),
          ],
        ),
        const SizedBox(height: TdSpace.sm),
        if (List.generate(options.length, usable).contains(false)) ...[
          Text(l10n.reviewCandidatesAlike, style: text.bodyMedium),
          const SizedBox(height: TdSpace.sm),
        ],
        if (anyUsable)
          TdPrimaryButton(
            label: l10n.reviewUseLocation,
            icon: Icons.place_outlined,
            onPressed: chosen == null ? null : () => choose(LineLocated(chosen)),
          ),
      ],
      if (line.geo?.status == GeoStatus.failed) ...[
        const SizedBox(height: TdSpace.sm),
        TdSecondaryButton(
          label: l10n.entryRetryLocate,
          icon: Icons.refresh,
          onPressed: () => choose(const LineRetryLocate()),
        ),
      ],
    ];
  }
}

/// Encomendas que podem ser a mesma parada. Mostra todas, inclusive as que a busca esconde.
class GroupReviewSheet extends ConsumerWidget {
  const GroupReviewSheet({required this.batchId, required this.lineNos, super.key});

  final String batchId;
  final List<int> lineNos;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    _closeWhenGone(context, ref, batchId);
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final batch = ref.watch(addressEntryProvider).batch;
    final lines = [for (final no in lineNos) ?(batch?.id == batchId ? lineOf(batch, no) : null)];
    if (lines.isEmpty) {
      return const SizedBox.shrink();
    }
    final decidable = groupDecidable(batch, lineNos);
    return _SheetBody(
      title: lineTitle(l10n, lines.first),
      subtitle: l10n.reviewGroupQuestion(lines.length),
      children: [
        if (!decidable) ...[TdInlineMessage.info(l10n.reviewGroupBlocked), const SizedBox(height: TdSpace.md)],
        for (final line in lines) ...[
          Text(lineTitle(l10n, line), style: text.titleMedium),
          Text(
            [linePlace(l10n, line), if (line.groupConfirmed == true) l10n.reviewMemberConfirmed].join('\n'),
            style: text.bodyMedium,
          ),
          if (decidable)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Semantics(
                label: l10n.reviewSeparateLabel(line.lineNo ?? 0),
                excludeSemantics: true,
                button: true,
                onTap: () => Navigator.of(context).pop(GroupChoice(separate: line.lineNo)),
                child: TdTextButton(
                  label: l10n.reviewSeparate,
                  onPressed: () => Navigator.of(context).pop(GroupChoice(separate: line.lineNo)),
                ),
              ),
            ),
          const SizedBox(height: TdSpace.md),
        ],
        if (decidable) ...[
          Text(l10n.reviewGroupHint, style: text.bodyMedium),
          const SizedBox(height: TdSpace.sm),
          TdPrimaryButton(
            label: l10n.reviewConfirmGroup,
            icon: Icons.check,
            onPressed: () => Navigator.of(context).pop(const GroupChoice()),
          ),
        ],
      ],
    );
  }
}

/// O lote do painel deixou de existir (troca de conta, descarte): o painel sai junto.
void _closeWhenGone(BuildContext context, WidgetRef ref, String batchId) {
  ref.listen(addressEntryProvider.select((s) => s.batch?.id), (_, id) {
    if (id != batchId) {
      Navigator.of(context).pop();
    }
  });
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: TdSpace.xs),
    child: Semantics(header: true, child: Text(text, style: Theme.of(context).textTheme.titleMedium)),
  );
}

class _SheetBody extends StatelessWidget {
  const _SheetBody({required this.title, required this.subtitle, required this.children});

  final String title;
  final String subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(TdSpace.screen, TdSpace.sm, TdSpace.screen, TdSpace.xl),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(header: true, child: Text(title, style: Theme.of(context).textTheme.titleLarge)),
        const SizedBox(height: TdSpace.xs),
        Text(subtitle, style: Theme.of(context).textTheme.bodyMedium),
        const SizedBox(height: TdSpace.lg),
        ...children,
      ],
    ),
  );
}
