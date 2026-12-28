/// Caminhos do app. Um lugar só, para deep links futuros e testes.
abstract final class AppRoutes {
  static const start = '/start';
  static const login = '/login';
  static const register = '/register';
  static const forgotPassword = '/forgot-password';

  /// Aceita `?token=` (link do e-mail, quando App Links/Universal Links existirem) ou o código colado.
  static const resetPassword = '/reset-password';

  /// Telas de quem ainda não entrou.
  static const signedOut = {login, register, forgotPassword, resetPassword};
  static const home = '/';

  /// Rota de trabalho do dia.
  static const routePattern = '/route/:id';
  static String route(String id) => '/route/${Uri.encodeComponent(id)}';

  /// Entrada de endereços (ciclo 3.2.1): digitar, colar e conferir.
  static const entryForm = '/entry/address';
  static const entryPaste = '/entry/paste';
  static const entryReview = '/entry/review';
  static const entryLabel = '/entry/label';

  static const settings = '/settings';
  static const settingsAccount = '/settings/account';
  static const settingsChangePassword = '/settings/account/password';
  static const settingsSignInMethods = '/settings/sign-in-methods';
  static const settingsSecurity = '/settings/security';
  static const settingsAppearance = '/settings/appearance';
  static const settingsNavigationApp = '/settings/navigation-app';
  static const settingsSounds = '/settings/sounds';
  static const settingsPrivacy = '/settings/privacy';
  static const settingsExport = '/settings/privacy/export';
  static const settingsDeleteAccount = '/settings/privacy/delete-account';

  static const devTools = '/dev';
  static const devComponents = '/dev/components';
  static const devDiagnostics = '/dev/diagnostics';
}
