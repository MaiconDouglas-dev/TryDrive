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
  static const devTools = '/dev';
  static const devComponents = '/dev/components';
  static const devDiagnostics = '/dev/diagnostics';
}
