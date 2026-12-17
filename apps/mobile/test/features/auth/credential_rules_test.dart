import 'package:delivery_intelligence/features/auth/domain/credential_rules.dart';
import 'package:flutter_test/flutter_test.dart';

/// Mesmas regras do backend (EmailAddress, PasswordPolicy); o servidor continua decidindo.
void main() {
  test('e-mail: normaliza e confere o formato', () {
    expect(CredentialRules.normalizeEmail('  A@B.Co '), 'a@b.co');
    expect(CredentialRules.isEmail('a@b.co'), isTrue);
    for (final bad in ['', 'a', 'a@b', 'a b@c.d', 'a@@b.c', '${'x' * 250}@b.co']) {
      expect(CredentialRules.isEmail(bad), isFalse, reason: bad);
    }
  });

  test('senha nova: tamanho e igual ao e-mail', () {
    expect(CredentialRules.checkNewPassword('1234567'), PasswordProblem.tooShort);
    expect(CredentialRules.checkNewPassword('12345678'), isNull);
    expect(CredentialRules.checkNewPassword('x' * 129), PasswordProblem.tooLong);
    expect(CredentialRules.checkNewPassword('😀' * 8), isNull, reason: 'conta caracteres, não unidades UTF-16');
    expect(
      CredentialRules.checkNewPassword('Pessoa@Example.com', email: 'pessoa@example.com'),
      PasswordProblem.sameAsEmail,
    );
    expect(CredentialRules.checkNewPassword('pessoa123', email: 'pessoa123@example.com'), PasswordProblem.sameAsEmail);
  });

  test('motivo do servidor vira o problema certo', () {
    expect(CredentialRules.fromServerReason('TOO_COMMON'), PasswordProblem.tooCommon);
    expect(CredentialRules.fromServerReason('OUTRO'), isNull);
  });

  test('código de redefinição tem o formato do token do servidor', () {
    expect(CredentialRules.isResetToken('A' * 43), isTrue);
    expect(CredentialRules.isResetToken(' ${'a_-' * 14}b '), isTrue);
    expect(CredentialRules.isResetToken('A' * 42), isFalse);
    expect(CredentialRules.isResetToken('${'A' * 42}='), isFalse);
  });
}
