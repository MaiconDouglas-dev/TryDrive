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

/// Linha de configuração: ícone, título, valor à direita e seta quando abre outra tela.
class TdSettingsTile extends StatelessWidget {
  const TdSettingsTile({
    required this.title,
    this.icon,
    this.value,
    this.onTap,
    this.trailing,
    this.destructive = false,
    super.key,
  });

  final String title;
  final IconData? icon;
  final String? value;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final colors = TdTheme.of(context).colors;
    final tint = destructive ? colors.error : null;
    return ListTile(
      leading: icon == null ? null : Icon(icon, color: tint),
      title: Text(title, style: TextStyle(color: tint)),
      trailing:
          trailing ??
          ConstrainedBox(
            // O valor nunca tira mais que 45% da largura: o título continua legível em telas estreitas e texto grande.
            constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.45),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (value != null)
                  Flexible(
                    child: Text(
                      value!,
                      overflow: TextOverflow.ellipsis,
                      // O trailing do ListTile herda texto pequeno; o valor usa o corpo (17) para ser lido de relance.
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: colors.textSecondary),
                    ),
                  ),
                if (onTap != null) Icon(Icons.chevron_right, color: colors.outline),
              ],
            ),
          ),
      onTap: onTap,
    );
  }
}
