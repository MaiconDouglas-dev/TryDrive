import 'package:delivery_intelligence/core/api/generated/delivery_api.dart';
import 'package:delivery_intelligence/features/address_entry/domain/correction_match.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('mesmo endereço em texto livre ou rotulado', () {
    const f = Fields(street: 'Rua São Teste', number: '30', city: 'Cidade Teste', state: 'SP', postalCode: '01310100');
    expect(sameAddress('rua sao teste, 30, Cidade Teste - SP, 01310-100', f), isTrue);
    expect(
      sameAddress('Logradouro: Rua São Teste | Número: 30 | Cidade: Cidade Teste | UF: SP | CEP: 01310-100', f),
      isTrue,
    );
  });

  test('número, campo a mais ou divisão diferente não são prova', () {
    const f = Fields(street: 'Rua Projetada', number: '2', complement: '145');
    expect(sameAddress('Rua Projetada, 3, 145', f), isFalse);
    expect(sameAddress('Rua Projetada, 2', f), isFalse);
    expect(sameAddress('Rua Projetada 2, 145', f), isFalse, reason: 'rua "Projetada 2", número 145');
    expect(sameAddress('Logradouro: Rua Projetada 2 | Número: 145', f), isFalse);
    expect(sameAddress('Rua Projetada, 2, 145', null), isFalse);
  });
}
