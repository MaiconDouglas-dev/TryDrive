import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api/api_providers.dart';
import '../core/design/design.dart';
import '../core/session/app_session.dart';
import '../features/address_entry/presentation/address_form_screen.dart';
import '../features/address_entry/presentation/paste_screen.dart';
import '../features/address_entry/presentation/review_screen.dart';
import '../features/address_entry/domain/address_input.dart';
import '../features/label_scan/presentation/label_scan_screen.dart';
import '../features/dev_tools/component_catalog_screen.dart';
import '../features/dev_tools/dev_tools_screen.dart';
import '../features/diagnostics/diagnostics_screen.dart';
import '../features/settings/presentation/account_screen.dart';
import '../features/settings/presentation/preference_screens.dart';
import '../features/settings/presentation/privacy_screens.dart';
import '../features/settings/presentation/security_screen.dart';
import '../features/settings/presentation/settings_screen.dart';
import '../features/settings/presentation/sign_in_methods_screen.dart';
import '../features/routes/presentation/home_screen.dart';
import '../features/routes/presentation/route_screen.dart';
import '../features/start/start_screen.dart';
import '../features/auth/presentation/forgot_password_screen.dart';
import '../features/auth/presentation/login_screen.dart';
import '../features/auth/presentation/register_screen.dart';
import '../features/auth/presentation/reset_password_screen.dart';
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
      return AppRoutes.signedOut.contains(location) || isDev ? null : AppRoutes.login;
    case SessionStatus.authenticated:
      return location == AppRoutes.start || AppRoutes.signedOut.contains(location) ? AppRoutes.home : null;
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
      GoRoute(path: AppRoutes.login, pageBuilder: (context, state) => _page(context, state, const LoginScreen())),
      GoRoute(path: AppRoutes.register, pageBuilder: (context, state) => _page(context, state, const RegisterScreen())),
      GoRoute(
        path: AppRoutes.forgotPassword,
        pageBuilder: (context, state) => _page(context, state, const ForgotPasswordScreen()),
      ),
      GoRoute(
        path: AppRoutes.resetPassword,
        pageBuilder: (context, state) =>
            _page(context, state, ResetPasswordScreen(token: state.uri.queryParameters['token'])),
      ),
      GoRoute(path: AppRoutes.home, pageBuilder: (context, state) => _page(context, state, const HomeScreen())),
      GoRoute(
        path: AppRoutes.routePattern,
        pageBuilder: (context, state) => _page(context, state, RouteScreen(routeId: state.pathParameters['id']!)),
      ),
      GoRoute(
        path: AppRoutes.entryForm,
        pageBuilder: (context, state) => _page(context, state, switch (state.extra) {
          final ScanFormRequest request => AddressFormScreen(initial: request.initial, forScan: true),
          final AddressInput initial => AddressFormScreen(initial: initial),
          _ => const AddressFormScreen(),
        }),
      ),
      GoRoute(
        path: AppRoutes.entryLabel,
        pageBuilder: (context, state) => _page(context, state, const LabelScanScreen()),
      ),
      GoRoute(path: AppRoutes.entryPaste, pageBuilder: (context, state) => _page(context, state, const PasteScreen())),
      GoRoute(
        path: AppRoutes.entryReview,
        pageBuilder: (context, state) => _page(context, state, const ReviewScreen()),
      ),
      GoRoute(
        path: AppRoutes.settings,
        pageBuilder: (context, state) => _page(context, state, const SettingsScreen()),
        routes: [
          GoRoute(
            path: 'account',
            pageBuilder: (context, state) => _page(context, state, const AccountScreen()),
            routes: [
              GoRoute(
                path: 'password',
                pageBuilder: (context, state) => _page(context, state, const ChangePasswordScreen()),
              ),
            ],
          ),
          GoRoute(
            path: 'sign-in-methods',
            pageBuilder: (context, state) => _page(context, state, const SignInMethodsScreen()),
          ),
          GoRoute(path: 'security', pageBuilder: (context, state) => _page(context, state, const SecurityScreen())),
          GoRoute(path: 'appearance', pageBuilder: (context, state) => _page(context, state, const AppearanceScreen())),
          GoRoute(
            path: 'navigation-app',
            pageBuilder: (context, state) => _page(context, state, const NavigationAppScreen()),
          ),
          GoRoute(path: 'sounds', pageBuilder: (context, state) => _page(context, state, const SoundsScreen())),
          GoRoute(
            path: 'privacy',
            pageBuilder: (context, state) => _page(context, state, const PrivacyScreen()),
            routes: [
              GoRoute(path: 'export', pageBuilder: (context, state) => _page(context, state, const ExportScreen())),
              GoRoute(
                path: 'delete-account',
                pageBuilder: (context, state) => _page(context, state, const DeleteAccountScreen()),
              ),
            ],
          ),
        ],
      ),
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
