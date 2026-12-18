import 'package:delivery_intelligence/features/address_entry/domain/address_input.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('endereço digitado', () {
    test('todos os campos viram a linha rotulada que o parser do servidor lê', () {
      const input = AddressInput(
        street: 'Avenida Paulista',
        number: '1578',
        complement: 'Apto 11',
        district: 'Bela Vista',
        city: 'São Paulo',
        state: 'sp',
        postalCode: '01310-200',
        parcelId: 'SINT-0001',
      );
      expect(input.validate(), isEmpty);
      expect(
        input.toLine(),
        'Pedido: SINT-0001 | Logradouro: Avenida Paulista | Número: 1578 | Complemento: Apto 11 | Bairro: Bela Vista'
        ' | Cidade: São Paulo | UF: SP | CEP: 01310200',
      );
    });

    test('campos opcionais vazios ficam de fora; S/N quando não há número', () {
      const input = AddressInput(street: 'Rua Sete', noNumber: true, postalCode: '13010000');
      expect(input.validate(), isEmpty);
      expect(input.toLine(), 'Logradouro: Rua Sete | Número: S/N | CEP: 13010000');
    });

    test('separadores do parser dentro de um campo não quebram a linha', () {
      const input = AddressInput(street: 'Rua A | B; C', number: '10', city: 'Campinas', state: 'SP');
      expect(input.toLine(), 'Logradouro: Rua A , B, C | Número: 10 | Cidade: Campinas | UF: SP');
    });

    test('aponta o que falta ou está errado antes de adicionar', () {
      expect(const AddressInput(street: '').validate(), {
        AddressInputError.streetRequired,
        AddressInputError.numberRequired,
        AddressInputError.localityRequired,
      });
      expect(
        const AddressInput(
          street: 'Rua X',
          number: '12-B',
          city: 'Campinas',
          state: 'XX',
          postalCode: '1301-000',
          parcelId: 'ab',
        ).validate(),
        {
          AddressInputError.numberInvalid,
          AddressInputError.stateInvalid,
          AddressInputError.postalCodeInvalid,
          AddressInputError.parcelInvalid,
        },
      );
      expect(const AddressInput(street: 'Rua X', number: '150A', city: 'Campinas', state: 'SP').validate(), isEmpty);
    });

    test('linha final acima de 300 caracteres é recusada no aparelho', () {
      final input = AddressInput(street: 'Rua X', number: '1', complement: 'a' * 300, city: 'Campinas', state: 'SP');
      expect(input.validate(), {AddressInputError.tooLong});
    });
  });

  group('prévia da lista colada', () {
    test('ignora linhas vazias e conta só as úteis', () {
      final preview = DraftPreview.of('\n  Rua A, 1  \n\n\r\nRua B, 2\n   \n');
      expect(preview.count, 2);
      expect(preview.text, 'Rua A, 1\nRua B, 2');
      expect(preview.canSubmit, isTrue);
    });

    test('repetidas são sinalizadas, nunca removidas', () {
      final preview = DraftPreview.of('Rua A, 1\nrua a,  1\nRua B, 2');
      expect(preview.count, 3);
      expect(preview.lines[1].duplicateOf, 0);
      expect(preview.duplicateCount, 1);
      expect(preview.canSubmit, isTrue);
    });

    test('linha acima de 300 caracteres bloqueia o envio até ser corrigida', () {
      final preview = DraftPreview.of('Rua A, 1\n${'x' * 301}');
      expect(preview.tooLongCount, 1);
      expect(preview.canSubmit, isFalse);
      expect(DraftPreview.of('x' * 300).canSubmit, isTrue);
    });

    test('limites de 500 linhas e 50.000 caracteres', () {
      expect(DraftPreview.of(List.filled(500, 'Rua A, 1').join('\n')).canSubmit, isTrue);
      final many = DraftPreview.of(List.filled(501, 'Rua A, 1').join('\n'));
      expect(many.tooManyLines, isTrue);
      expect(many.canSubmit, isFalse);
      final long = DraftPreview.of(List.filled(200, 'r' * 260).join('\n'));
      expect(long.totalChars, greaterThan(ImportLimits.maxChars));
      expect(long.tooManyChars, isTrue);
      expect(long.canSubmit, isFalse);
    });
  });
}
