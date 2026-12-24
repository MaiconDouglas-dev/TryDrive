import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/routes.dart';
import '../../../core/design/design.dart';
import '../../../l10n/app_localizations.dart';
import '../application/address_entry_controller.dart';
import '../domain/address_input.dart';
import 'entry_messages.dart';
import 'pending_review_notice.dart';

/// Lista colada (RF-04.2): uma linha por endereço. O texto fica no rascunho em memória a cada alteração, então voltar,
/// ir ao segundo plano ou abrir outra tela não perde nada. A área de transferência só é lida no toque do usuário.
class PasteScreen extends ConsumerStatefulWidget {
  const PasteScreen({super.key});

  @override
  ConsumerState<PasteScreen> createState() => _PasteScreenState();
}

class _PasteScreenState extends ConsumerState<PasteScreen> {
  final _text = TextEditingController();
  String? _clipboardMessage;

  @override
  void initState() {
    super.initState();
    _text.text = ref.read(addressEntryProvider).text;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _changed(String value) {
    ref.read(addressEntryProvider.notifier).setText(value);
    setState(() => _clipboardMessage = null);
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) {
      return;
    }
    final pasted = data?.text?.trim() ?? '';
    if (pasted.isEmpty) {
      setState(() => _clipboardMessage = AppLocalizations.of(context).entryPasteClipboardEmpty);
      return;
    }
    final current = _text.text.trimRight();
    final next = current.isEmpty ? pasted : '$current\n$pasted';
    _text.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    _changed(next);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final state = ref.watch(addressEntryProvider);
    // O rascunho mudou fora daqui (confirmação concluída, troca de conta): linhas já usadas não voltam pelo campo.
    ref.listen(addressEntryProvider.select((s) => s.text), (_, text) {
      if (text != _text.text) {
        setState(() => _text.text = text);
      }
    });
    if (state.draftLocked) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.entryPasteTitle)),
        body: SafeArea(top: false, child: PendingReviewNotice(message: lockedMessage(l10n, state))),
      );
    }
    final preview = DraftPreview.of(_text.text);
    final colors = TdTheme.of(context).colors;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.entryPasteTitle)),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(TdSpace.screen),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [
            TdSecondaryButton(
              label: l10n.entryPasteFromClipboard,
              icon: Icons.content_paste_go_outlined,
              onPressed: state.busy ? null : _pasteFromClipboard,
            ),
            if (_clipboardMessage != null) ...[
              const SizedBox(height: TdSpace.sm),
              TdInlineMessage.info(_clipboardMessage!),
            ],
            const SizedBox(height: TdSpace.md),
            TdTextField(
              label: l10n.entryPasteLabel,
              controller: _text,
              enabled: !state.busy,
              minLines: 8,
              maxLines: 16,
              keyboardType: TextInputType.multiline,
              textInputAction: TextInputAction.newline,
              onChanged: _changed,
            ),
            const SizedBox(height: TdSpace.xs),
            Semantics(
              liveRegion: true,
              child: Text(
                l10n.entryPasteCount(preview.count),
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
              ),
            ),
            if (preview.tooManyLines) ...[
              const SizedBox(height: TdSpace.sm),
              TdInlineMessage.error(l10n.entryTooManyLines(preview.count, ImportLimits.maxLines)),
            ],
            if (preview.tooManyChars) ...[
              const SizedBox(height: TdSpace.sm),
              TdInlineMessage.error(l10n.entryTooManyChars(ImportLimits.maxChars)),
            ],
            if (preview.tooLongCount > 0) ...[
              const SizedBox(height: TdSpace.sm),
              TdInlineMessage.warning(l10n.entryLineTooLong(ImportLimits.maxLineChars)),
            ],
            const SizedBox(height: TdSpace.xl),
            TdPrimaryButton(
              label: l10n.entryReviewAction,
              icon: Icons.fact_check_outlined,
              onPressed: preview.isEmpty || state.busy ? null : () => context.pushReplacement(AppRoutes.entryReview),
            ),
          ],
        ),
      ),
    );
  }
}
