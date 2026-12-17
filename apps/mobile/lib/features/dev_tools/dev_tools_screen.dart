import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/routes.dart';
import '../../core/design/design.dart';
import '../../l10n/app_localizations.dart';

/// Só em dev e fora de release (`AppConfig.devToolsEnabled`): as rotas nem existem nos outros builds.
class DevToolsScreen extends StatelessWidget {
  const DevToolsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.devToolsTitle)),
      body: ListView(
        padding: const EdgeInsets.all(TdSpace.screen),
        children: [
          TdGroupedSection(
            children: [
              TdSettingsTile(
                icon: Icons.palette_outlined,
                title: l10n.devComponentsTitle,
                onTap: () => context.push(AppRoutes.devComponents),
              ),
              TdSettingsTile(
                icon: Icons.network_check,
                title: l10n.diagnosticsTitle,
                onTap: () => context.push(AppRoutes.devDiagnostics),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
