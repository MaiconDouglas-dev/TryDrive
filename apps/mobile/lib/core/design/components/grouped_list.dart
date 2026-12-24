import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import '../tokens.dart';

/// Lista agrupada (estilo Ajustes): título opcional, itens numa superfície arredondada com divisórias, rodapé opcional.
class TdGroupedSection extends StatelessWidget {
  const TdGroupedSection({required this.children, this.header, this.footer, super.key});

  final String? header;
  final String? footer;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = TdTheme.of(context).colors;
    final caption = Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.textSecondary);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (header != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(TdSpace.md, 0, TdSpace.md, TdSpace.xs),
            child: Semantics(header: true, child: Text(header!.toUpperCase(), style: caption)),
          ),
        Material(
          color: colors.surface,
          borderRadius: BorderRadius.circular(TdRadius.group),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (var i = 0; i < children.length; i++) ...[if (i > 0) const Divider(indent: TdSpace.md), children[i]],
            ],
          ),
        ),
        if (footer != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(TdSpace.md, TdSpace.xs, TdSpace.md, 0),
            child: Text(footer!, style: caption),
          ),
      ],
    );
  }
}

/// Uma linha de [TdGroupedSection] solta, para listas longas: a tela só constrói as que aparecem.
class TdGroupedRow extends StatelessWidget {
  const TdGroupedRow({required this.child, required this.first, required this.last, super.key});

  final Widget child;
  final bool first;
  final bool last;

  @override
  Widget build(BuildContext context) => Material(
    color: TdTheme.of(context).colors.surface,
    borderRadius: BorderRadius.vertical(
      top: first ? const Radius.circular(TdRadius.group) : Radius.zero,
      bottom: last ? const Radius.circular(TdRadius.group) : Radius.zero,
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        if (!first) const Divider(indent: TdSpace.md),
        child,
      ],
    ),
  );
}

/// Linha de configuração: ícone, título, valor à direita e seta quando abre outra tela.
/// `subtitle` fica abaixo do título e nunca é cortado: para valores longos que precisam ser lidos inteiros (e-mail).
class TdSettingsTile extends StatelessWidget {
  const TdSettingsTile({
    required this.title,
    this.icon,
    this.subtitle,
    this.value,
    this.onTap,
    this.trailing,
    this.destructive = false,
    super.key,
  });

  final String title;
  final IconData? icon;
  final String? subtitle;
  final String? value;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final colors = TdTheme.of(context).colors;
    final tint = destructive ? colors.error : null;
    final valueStyle = Theme.of(context).textTheme.bodyLarge?.copyWith(color: colors.textSecondary);
    return LayoutBuilder(
      builder: (context, constraints) {
        // Título e valor lado a lado só quando os dois cabem inteiros. Se não couberem (tela estreita ou
        // texto ampliado), o valor desce para baixo do título, inteiro: nenhuma palavra é quebrada no meio.
        final stacked =
            value != null && trailing == null && !_fitsSideBySide(context, constraints.maxWidth, valueStyle);
        final showTrailing = trailing != null || (value != null && !stacked) || onTap != null;
        final lines = [
          if (stacked) Text(value!, style: valueStyle),
          if (subtitle != null) Text(subtitle!, style: TextStyle(color: colors.textSecondary)),
        ];
        return ListTile(
          leading: icon == null ? null : Icon(icon, color: tint),
          title: Text(title, style: TextStyle(color: tint)),
          subtitle: lines.isEmpty
              ? null
              : lines.length == 1
              ? lines.single
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: lines),
          trailing: !showTrailing
              ? null
              : trailing ??
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // O trailing do ListTile herda texto pequeno; o valor usa o corpo (17) para ser lido de relance.
                        if (value != null && !stacked) Text(value!, style: valueStyle),
                        if (onTap != null) Icon(Icons.chevron_right, color: colors.outline),
                      ],
                    ),
          onTap: onTap,
        );
      },
    );
  }

  bool _fitsSideBySide(BuildContext context, double maxWidth, TextStyle? valueStyle) {
    final scaler = MediaQuery.textScalerOf(context);
    double widthOf(String text, TextStyle? style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: Directionality.of(context),
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final w = painter.width;
      painter.dispose();
      return w;
    }

    final titleStyle = Theme.of(context).listTileTheme.titleTextStyle ?? Theme.of(context).textTheme.bodyLarge;
    // Folgas do ListTile: 16 + 16 de margem, 24 de ícone + 16 de espaço, 16 entre título e valor, 24 da seta.
    final chrome = 32 + (icon == null ? 0 : 40) + 16 + (onTap == null ? 0 : 24);
    return widthOf(title, titleStyle) + widthOf(value!, valueStyle) + chrome <= maxWidth;
  }
}

/// Opção de uma escolha única dentro de um grupo (marca de seleção à direita, como nos Ajustes do sistema).
/// Leitores de tela anunciam como botão selecionado/não selecionado.
class TdChoiceTile extends StatelessWidget {
  const TdChoiceTile({required this.title, required this.selected, required this.onTap, this.subtitle, super.key});

  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = TdTheme.of(context).colors;
    // `selected` no próprio ListTile: é o nó dele que o leitor de tela anuncia (a cor do texto não muda).
    return Semantics(
      inMutuallyExclusiveGroup: true,
      child: ListTile(
        selected: selected,
        selectedColor: colors.textPrimary,
        title: Text(title),
        subtitle: subtitle == null ? null : Text(subtitle!, style: TextStyle(color: colors.textSecondary)),
        trailing: selected ? Icon(Icons.check, color: colors.accentText) : const SizedBox(width: 24),
        onTap: onTap,
      ),
    );
  }
}

/// Liga/desliga com o controle nativo de cada plataforma.
class TdSwitchTile extends StatelessWidget {
  const TdSwitchTile({required this.title, required this.value, required this.onChanged, this.icon, super.key});

  final String title;
  final IconData? icon;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile.adaptive(
    secondary: icon == null ? null : Icon(icon),
    title: Text(title),
    value: value,
    onChanged: onChanged,
  );
}
