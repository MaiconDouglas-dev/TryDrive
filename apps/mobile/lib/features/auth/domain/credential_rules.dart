/// Regras de e-mail e senha iguais às do backend (identity/domain/EmailAddress e PasswordPolicy). Validar aqui só
/// poupa uma ida ao servidor; o servidor continua sendo quem decide (lista de senhas comuns, e-mail como senha…).
abstract final class CredentialRules {
  static const minPasswordLength = 8;
  static const maxPasswordLength = 128;
  static const maxEmailLength = 254;

  static final _emailShape = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  static String normalizeEmail(String raw) => raw.trim().toLowerCase();

  static bool isEmail(String raw) {
    final email = normalizeEmail(raw);
    return email.length <= maxEmailLength && _emailShape.hasMatch(email);
  }

  static PasswordProblem? checkNewPassword(String password, {String? email}) {
    final length = password.runes.length;
    if (length < minPasswordLength) {
      return PasswordProblem.tooShort;
    }
    if (length > maxPasswordLength) {
      return PasswordProblem.tooLong;
    }
    if (email != null) {
      final lower = password.toLowerCase();
      final normalized = normalizeEmail(email);
      final at = normalized.indexOf('@');
      if (lower == normalized || (at > 0 && lower == normalized.substring(0, at))) {
        return PasswordProblem.sameAsEmail;
      }
    }
    return null;
  }

  /// `reason` do erro WEAK_PASSWORD do backend.
  static PasswordProblem? fromServerReason(String? reason) => switch (reason) {
    'TOO_SHORT' => PasswordProblem.tooShort,
    'TOO_LONG' => PasswordProblem.tooLong,
    'TOO_COMMON' => PasswordProblem.tooCommon,
    'SAME_AS_EMAIL' => PasswordProblem.sameAsEmail,
    _ => null,
  };

  /// Token opaco do e-mail de recuperação: 43 caracteres base64url.
  static bool isResetToken(String raw) => RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(raw.trim());
}

enum PasswordProblem { tooShort, tooLong, tooCommon, sameAsEmail }
