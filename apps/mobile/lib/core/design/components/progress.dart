import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import '../tokens.dart';

/// Quanto já foi feito, de 0 a 1. O texto ao lado diz os números: a barra não é lida pelo leitor de tela.
class TdProgressBar extends StatelessWidget {
  const TdProgressBar({required this.value, super.key});

  final double value;

  @override
  Widget build(BuildContext context) {
    final colors = TdTheme.of(context).colors;
    return ExcludeSemantics(
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: value.clamp(0, 1).toDouble()),
        duration: TdMotion.of(context, TdMotion.emphasized),
        builder: (context, shown, _) => LinearProgressIndicator(
          value: shown,
          minHeight: TdSpace.xs,
          borderRadius: BorderRadius.circular(TdSpace.xxs),
          color: colors.accentText,
          backgroundColor: colors.separator,
        ),
      ),
    );
  }
}

/// Superfície de destaque para o que importa agora na tela.
class TdCard extends StatelessWidget {
  const TdCard({required this.child, this.highlighted = false, super.key});

  final Widget child;

  /// Contorno na cor de destaque.
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final colors = TdTheme.of(context).colors;
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TdRadius.group),
        side: highlighted ? BorderSide(color: colors.accentText, width: 2) : BorderSide.none,
      ),
      child: Padding(padding: const EdgeInsets.all(TdSpace.lg), child: child),
    );
  }
}
