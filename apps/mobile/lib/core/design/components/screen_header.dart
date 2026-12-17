import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import '../tokens.dart';

/// Título grande de tela com subtítulo opcional (hierarquia: Large Title 34 / Secondary 15).
class TdScreenHeader extends StatelessWidget {
  const TdScreenHeader({required this.title, this.subtitle, super.key});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(header: true, child: Text(title, style: text.displaySmall)),
        if (subtitle != null) ...[
          const SizedBox(height: TdSpace.xs),
          Text(subtitle!, style: text.bodyLarge?.copyWith(color: TdTheme.of(context).colors.textSecondary)),
        ],
      ],
    );
  }
}
