import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/routes.dart';
import '../../core/api/api_providers.dart';
import '../../core/design/design.dart';
import '../../core/session/app_session.dart';
import '../../l10n/app_localizations.dart';

/// Entrada para quem não tem sessão. As ações de login e cadastro (e-mail, Apple, Google) chegam no ciclo 3.1.3;
/// aqui ficam a marca, a proposta e o aviso de sessão expirada.
class WelcomeScreen extends ConsumerWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final colors = TdTheme.of(context).colors;
    final expired = ref.watch(appSessionProvider) == SessionStatus.expired;
    final devTools = ref.watch(appConfigProvider).devToolsEnabled;
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.all(TdSpace.screen),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight - TdSpace.screen * 2),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  if (expired) TdInlineMessage.warning(l10n.welcomeSessionExpired) else const SizedBox.shrink(),
                  Column(
                    children: [
                      const SizedBox(height: TdSpace.xxl),
                      const TdBrandMark(size: 96),
                      const SizedBox(height: TdSpace.xl),
                      Semantics(
                        header: true,
                        child: Text(l10n.brandName, style: text.displaySmall, textAlign: TextAlign.center),
                      ),
                      const SizedBox(height: TdSpace.sm),
                      Text(
                        l10n.brandTagline,
                        style: text.bodyLarge?.copyWith(color: colors.textSecondary),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: TdSpace.xxl),
                    ],
                  ),
                  if (devTools)
                    TdTextButton(label: l10n.devToolsTitle, onPressed: () => context.push(AppRoutes.devTools))
                  else
                    const SizedBox.shrink(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
