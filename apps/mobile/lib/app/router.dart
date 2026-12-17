import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api/api_providers.dart';
import '../core/design/design.dart';
import '../core/session/app_session.dart';
import '../features/account/session_home_screen.dart';
import '../features/dev_tools/component_catalog_screen.dart';
import '../features/dev_tools/dev_tools_screen.dart';
import '../features/diagnostics/diagnostics_screen.dart';
import '../features/start/start_screen.dart';
import '../features/welcome/welcome_screen.dart';
import '../l10n/app_localizations.dart';
import 'routes.dart';

/// Para onde a sessão manda o usuário. Função pura: testada para todo estado × caminho, sem laço (o destino de um
/// redirecionamento nunca é redirecionado de novo).
String? redirectFor(SessionStatus status, String location, {required bool devTools}) {
  final isDev = devTools && (location == AppRoutes.devTools || location.startsWith('${AppRoutes.devTools}/'));
  switch (status) {
    case SessionStatus.initializing:
    case SessionStatus.failed:
      return location == AppRoutes.start ? null : AppRoutes.start;
    case SessionStatus.unauthenticated:
    case SessionStatus.expired:
      return location == AppRoutes.welcome || isDev ? null : AppRoutes.welcome;
    case SessionStatus.authenticated:
      return location == AppRoutes.start || location == AppRoutes.welcome ? AppRoutes.home : null;
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  final devTools = ref.watch(appConfigProvider).devToolsEnabled;
  final session = ValueNotifier(ref.read(appSessionProvider));
  ref.listen(appSessionProvider, (_, next) => session.value = next);
  final router = GoRouter(
    initialLocation: AppRoutes.start,
    refreshListenable: session,
    redirect: (context, state) => redirectFor(session.value, state.matchedLocation, devTools: devTools),
    errorBuilder: (context, state) => const _NotFoundScreen(),
    routes: [
      GoRoute(path: AppRoutes.start, pageBuilder: (context, state) => _page(context, state, const StartScreen())),
      GoRoute(path: AppRoutes.welcome, pageBuilder: (context, state) => _page(context, state, const WelcomeScreen())),
      GoRoute(path: AppRoutes.home, pageBuilder: (context, state) => _page(context, state, const SessionHomeScreen())),
      if (devTools)
        GoRoute(
          path: AppRoutes.devTools,
          pageBuilder: (context, state) => _page(context, state, const DevToolsScreen()),
          routes: [
            GoRoute(
              path: 'components',
              pageBuilder: (context, state) => _page(context, state, const ComponentCatalogScreen()),
            ),
            GoRoute(
              path: 'diagnostics',
              pageBuilder: (context, state) => _page(context, state, const DiagnosticsScreen()),
            ),
          ],
        ),
    ],
  );
  ref.onDispose(() {
    router.dispose();
    session.dispose();
  });
  return router;
});

/// Transição nativa da plataforma (deslizar com gesto de voltar no iOS, voltar preditivo no Android); sem transição
/// quando o sistema pede para reduzir movimento.
Page<void> _page(BuildContext context, GoRouterState state, Widget child) => MediaQuery.disableAnimationsOf(context)
    ? NoTransitionPage<void>(key: state.pageKey, child: child)
    : MaterialPage<void>(key: state.pageKey, child: child);

class _NotFoundScreen extends StatelessWidget {
  const _NotFoundScreen();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(TdSpace.screen),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TdErrorView(title: l10n.notFoundTitle, message: l10n.notFoundBody),
                const SizedBox(height: TdSpace.xl),
                TdPrimaryButton(label: l10n.notFoundAction, onPressed: () => context.go(AppRoutes.home)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
