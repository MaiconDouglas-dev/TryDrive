import 'package:material_ui/material_ui.dart';

import '../../../l10n/app_localizations.dart';
import '../theme.dart';
import '../tokens.dart';
import 'haptics.dart';

/// Ação principal da tela (verde-limão, texto escuro). Uma por tela. Ocupa a largura disponível.
/// `onPressed == null` desabilita; [loading] desabilita e mostra progresso mantendo o rótulo para leitores de tela.
class TdPrimaryButton extends StatefulWidget {
  const TdPrimaryButton({
    required this.label,
    required this.onPressed,
    this.loading = false,
    this.icon,
    this.focusNode,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final IconData? icon;

  /// Para quem precisa devolver o foco ao botão (ex.: menu ancorado nele).
  final FocusNode? focusNode;

  @override
  State<TdPrimaryButton> createState() => _TdPrimaryButtonState();
}

class _TdPrimaryButtonState extends State<TdPrimaryButton> with SingleTickerProviderStateMixin {
  final _states = WidgetStatesController();
  late final _scale = AnimationController.unbounded(vsync: this, value: 1);
  bool _pressed = false;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _states.addListener(_onStateChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion) _scale.value = 1;
  }

  void _onStateChanged() {
    // Usa a pressão do próprio botão. Rolagem e cancelamento também soltam a mola.
    final pressed = _states.value.contains(WidgetState.pressed);
    if (pressed == _pressed) return;
    _pressed = pressed;
    if (_reduceMotion) return;
    _scale.animateTo(
      pressed ? 0.97 : 1,
      duration: pressed ? TdMotion.quick : TdMotion.standard,
      curve: pressed ? Curves.easeOut : Curves.easeOutBack,
    );
  }

  @override
  void dispose() {
    _states.dispose();
    _scale.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _scale,
    builder: (context, child) => Transform.scale(scale: _scale.value, transformHitTests: false, child: child),
    child: SizedBox(
      width: double.infinity,
      child: FilledButton(
        statesController: _states,
        focusNode: widget.focusNode,
        onPressed: widget.loading || widget.onPressed == null
            ? null
            : () {
                TdHapticsScope.lightImpact(context);
                widget.onPressed!();
              },
        child: _ButtonContent(label: widget.label, icon: widget.icon, loading: widget.loading),
      ),
    ),
  );
}

/// Ação alternativa (superfície com borda). Mesmo tamanho do principal.
/// [destructive]: texto e borda na cor de erro, para ações irreversíveis (nunca o verde-limão).
class TdSecondaryButton extends StatelessWidget {
  const TdSecondaryButton({
    required this.label,
    required this.onPressed,
    this.loading = false,
    this.icon,
    this.destructive = false,
    this.focusNode,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final IconData? icon;
  final bool destructive;

  /// Para quem precisa devolver o foco ao botão (ex.: menu ancorado nele).
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final error = TdTheme.of(context).colors.error;
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton(
        focusNode: focusNode,
        onPressed: loading ? null : onPressed,
        style: destructive
            ? OutlinedButton.styleFrom(
                foregroundColor: error,
                side: BorderSide(color: error),
              )
            : null,
        child: _ButtonContent(label: label, icon: icon, loading: loading),
      ),
    );
  }
}

/// Ação de baixa ênfase (links, "Esqueci a senha").
class TdTextButton extends StatelessWidget {
  const TdTextButton({required this.label, required this.onPressed, super.key});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => TextButton(onPressed: onPressed, child: Text(label));
}

/// Botão só com ícone: [semanticLabel] é obrigatório (vira dica e rótulo de acessibilidade).
class TdIconButton extends StatelessWidget {
  const TdIconButton({required this.icon, required this.semanticLabel, required this.onPressed, super.key});

  final IconData icon;
  final String semanticLabel;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton(icon: Icon(icon), tooltip: semanticLabel, onPressed: onPressed);
}

class _ButtonContent extends StatelessWidget {
  const _ButtonContent({required this.label, required this.icon, required this.loading});

  final String label;
  final IconData? icon;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final Widget leading;
    if (loading) {
      final color = DefaultTextStyle.of(context).style.color;
      leading = Padding(
        padding: const EdgeInsets.only(right: 12),
        child: SizedBox.square(
          dimension: 18,
          child: MediaQuery.disableAnimationsOf(context)
              ? Icon(Icons.hourglass_empty, size: 18, color: color)
              : CircularProgressIndicator(strokeWidth: 2, color: color),
        ),
      );
    } else if (icon != null) {
      leading = Padding(padding: const EdgeInsets.only(right: 8), child: Icon(icon, size: 20));
    } else {
      leading = const SizedBox.shrink();
    }
    return Semantics(
      liveRegion: loading,
      label: loading ? AppLocalizations.of(context).commonLoading : null,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedSize(duration: TdMotion.of(context, TdMotion.quick), curve: Curves.easeOut, child: leading),
          Flexible(child: Text(label, textAlign: TextAlign.center)),
        ],
      ),
    );
  }
}
