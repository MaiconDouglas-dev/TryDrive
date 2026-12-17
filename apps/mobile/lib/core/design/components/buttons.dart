import 'package:material_ui/material_ui.dart';

import '../../../l10n/app_localizations.dart';
import '../theme.dart';
import 'haptics.dart';

/// Ação principal da tela (verde-limão, texto escuro). Uma por tela. Ocupa a largura disponível.
/// `onPressed == null` desabilita; [loading] desabilita e mostra progresso mantendo o rótulo para leitores de tela.
class TdPrimaryButton extends StatelessWidget {
  const TdPrimaryButton({required this.label, required this.onPressed, this.loading = false, this.icon, super.key});

  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: FilledButton(
      onPressed: loading || onPressed == null
          ? null
          : () {
              TdHapticsScope.lightImpact(context);
              onPressed!();
            },
      child: _ButtonContent(label: label, icon: icon, loading: loading),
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
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final IconData? icon;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final error = TdTheme.of(context).colors.error;
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton(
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
    final text = Flexible(child: Text(label, textAlign: TextAlign.center));
    if (loading) {
      final color = DefaultTextStyle.of(context).style.color;
      return Semantics(
        label: AppLocalizations.of(context).commonLoading,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2, color: color)),
            const SizedBox(width: 12),
            text,
          ],
        ),
      );
    }
    if (icon == null) {
      return Text(label, textAlign: TextAlign.center);
    }
    return Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 20), const SizedBox(width: 8), text]);
  }
}
