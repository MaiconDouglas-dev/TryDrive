import 'package:material_ui/material_ui.dart';

import '../../../l10n/app_localizations.dart';
import '../theme.dart';
import '../tokens.dart';

/// Carregamento com rótulo para leitores de tela.
class TdLoadingIndicator extends StatelessWidget {
  const TdLoadingIndicator({this.label, super.key});

  final String? label;

  @override
  Widget build(BuildContext context) {
    final text = label ?? AppLocalizations.of(context).commonLoading;
    return Semantics(
      label: text,
      liveRegion: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox.square(dimension: 28, child: CircularProgressIndicator(strokeWidth: 3)),
          if (label != null) ...[
            const SizedBox(height: TdSpace.sm),
            ExcludeSemantics(
              child: Text(label!, style: TextStyle(color: TdTheme.of(context).colors.textSecondary)),
            ),
          ],
        ],
      ),
    );
  }
}

enum TdMessageKind { success, error, warning, info }

/// Mensagem curta no fluxo da tela (não some sozinha). Anunciada por leitores de tela ao aparecer.
class TdInlineMessage extends StatelessWidget {
  const TdInlineMessage({required this.kind, required this.message, super.key});

  const TdInlineMessage.success(this.message, {super.key}) : kind = TdMessageKind.success;

  const TdInlineMessage.error(this.message, {super.key}) : kind = TdMessageKind.error;

  const TdInlineMessage.warning(this.message, {super.key}) : kind = TdMessageKind.warning;

  const TdInlineMessage.info(this.message, {super.key}) : kind = TdMessageKind.info;

  final TdMessageKind kind;
  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = TdTheme.of(context).colors;
    final (color, icon) = switch (kind) {
      TdMessageKind.success => (colors.success, Icons.check_circle_outline),
      TdMessageKind.error => (colors.error, Icons.error_outline),
      TdMessageKind.warning => (colors.warning, Icons.warning_amber_outlined),
      TdMessageKind.info => (colors.textSecondary, Icons.info_outline),
    };
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        padding: const EdgeInsets.all(TdSpace.sm),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(TdRadius.control),
          border: Border.all(color: color.withValues(alpha: 0.6)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(width: TdSpace.sm),
            Expanded(
              child: Text(message, style: TextStyle(color: colors.textPrimary)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Estado de erro de uma tela inteira, com ação de tentar de novo.
class TdErrorView extends StatelessWidget {
  const TdErrorView({required this.message, this.onRetry, this.title, super.key});

  final String? title;
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = TdTheme.of(context).colors;
    final text = Theme.of(context).textTheme;
    return Semantics(
      liveRegion: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.error_outline, size: 40, color: colors.error),
          const SizedBox(height: TdSpace.md),
          Text(title ?? l10n.commonErrorTitle, style: text.titleLarge, textAlign: TextAlign.center),
          const SizedBox(height: TdSpace.xs),
          Text(
            message,
            style: text.bodyLarge?.copyWith(color: colors.textSecondary),
            textAlign: TextAlign.center,
          ),
          if (onRetry != null) ...[
            const SizedBox(height: TdSpace.xl),
            OutlinedButton(onPressed: onRetry, child: Text(l10n.commonRetry)),
          ],
        ],
      ),
    );
  }
}
