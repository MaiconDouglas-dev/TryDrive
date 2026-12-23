import 'package:delivery_intelligence/features/address_entry/domain/address_input.dart';
import 'package:delivery_intelligence/features/label_scan/domain/label_parser.dart';
import 'package:flutter_test/flutter_test.dart';

/// Regressões da revisão de código do ciclo 3.2.2 (2026-12-23). Dados sintéticos.
AddressInput read(List<String> lines) => parseLabel(['DESTINATARIO', ...lines]).recipient!.input;

void main() {
  group('remetente nunca vira destino em silêncio', () {
    test('"R FLORES, 123" sem ponto é logradouro', () {
      final r = parseLabel([
        'Loja Sintetica Ltda', 'Av. Industrial, 500', 'Campinas - SP', 'CEP 13050-000', //
        'DESTINATARIO', 'Fulano de Teste', 'R FLORES, 123', 'Jardim Exemplo', 'Sao Paulo - SP', 'CEP 01310-100',
      ]);
      expect(r.recipient?.input.street, 'R FLORES');
      expect(r.recipient?.input.postalCode, '01310100');
    });

    test('destinatário marcado mas ilegível: não sugere o outro endereço', () {
      final r = parseLabel([
        'Loja Sintetica Ltda', 'Av. Industrial, 500', 'Campinas - SP', 'CEP 13050-000', //
        'DESTINATARIO', 'Fulano de Teste', '%%% 123', 'Sao Paulo - SP',
      ]);
      expect(r.recipient, isNull);
      expect(r.needsChoice, isTrue);
      expect(r.recipientMissing, isTrue);
    });

    for (final markers in [
      ['REMETENTE', 'DESTINATARIO'],
      ['DESTINATARIO', 'REMETENTE'],
      ['REMETENTE DESTINATARIO'],
    ]) {
      test('duas colunas $markers: pede escolha e não mistura cidade e CEP das colunas', () {
        final r = parseLabel([
          ...markers, 'Av. Industrial, 500', 'Rua das Flores, 123', 'Distrito', 'Jardim Exemplo', //
          'Campinas - SP', 'Sao Paulo - SP', '13050-000', '01310-100',
        ]);
        expect(r.recipient, isNull);
        expect(r.needsChoice, isTrue);
        expect(r.addresses, hasLength(2));
        for (final a in r.addresses) {
          expect(a.role, LabelRole.unknown);
          expect([a.input.district, a.input.city, a.input.state, a.input.postalCode], everyElement(isEmpty));
          expect(a.input.validate(), isNotEmpty);
        }
      });
    }
  });

  group('número que faz parte do nome da via', () {
    for (final (line, street, number) in [
      ('Rua 10, 250', 'Rua 10', '250'),
      ('Rua 10 250', 'Rua 10', '250'),
      ('Rua 10, S/N', 'Rua 10', ''),
      ('Rodovia BR 101, 500', 'Rodovia BR 101', '500'),
      ('Rua 7 de Setembro 123', 'Rua 7 de Setembro', '123'),
      ('Rua das Flores 123, Apto 4', 'Rua das Flores', '123'),
      ('Rua das Flores 123, 2 andar', 'Rua das Flores', '123'),
    ]) {
      test(line, () {
        final a = read([line, 'Centro', 'Goiania - GO', '74000-000']);
        expect((a.street, a.number), (street, number));
      });
    }

    for (final line in ['Rua 10', 'Rodovia SP 330 km 12', 'Rua 10 Quadra 5 Lote 3']) {
      test('$line: sem número vira dúvida, não palpite', () {
        final r = parseLabel(['DESTINATARIO', line, 'Goiania - GO']).recipient!;
        expect(r.input.street, line);
        expect(r.input.number, '');
        expect(r.doubts, contains(LabelDoubt.numberMissing));
      });
    }
  });

  group('CEP', () {
    for (final extra in ['Contrato 98765432', '98765432', 'CNPJ 12.345.678/0001-95', 'Agencia 05000-000']) {
      test('"$extra" não substitui o CEP', () {
        final lines = ['Rua das Flores, 123', 'Sao Paulo - SP', 'CEP 01310-100'];
        expect(read([...lines, extra]).postalCode, '01310100');
        expect(read([lines[0], extra, lines[1], lines[2]]).postalCode, '01310100');
      });
    }
    test('formato 01.310-100', () {
      expect(read(['Rua das Flores, 123', 'Sao Paulo - SP', 'CEP: 01.310-100']).postalCode, '01310100');
    });
    test('número solto de 8 dígitos no meio de outro texto não vira CEP', () {
      expect(read(['Rua das Flores, 123', 'Sao Paulo - SP', 'Contrato 98765432']).postalCode, '');
    });
  });

  group('nome e observação nunca viram endereço', () {
    for (final note in [
      'A/C Maria Sintetica', 'Aos cuidados de Maria Sintetica', 'Recebedor: Maria Sintetica', //
      'Referencia: casa da Maria Sintetica',
    ]) {
      test(note, () {
        final a = read(['Rua das Flores, 123', note, 'Jardim Exemplo', 'Sao Paulo - SP', '01310-100']);
        expect(a.district, 'Jardim Exemplo');
        expect(a.toLine(), isNot(contains('Maria')));
      });
    }
    test('na própria linha do logradouro', () {
      expect(read(['Rua das Flores, 123, A/C Maria Sintetica', 'Sao Paulo - SP']).toLine(), isNot(contains('Maria')));
    });
    test('duas linhas candidatas a bairro: deixa vazio e avisa', () {
      final r = parseLabel([
        'DESTINATARIO', 'Rua das Flores, 123', 'Maria Sintetica', 'Jardim Exemplo', 'Sao Paulo - SP', '01310-100', //
      ]).recipient!;
      expect(r.input.district, '');
      expect(r.doubts, contains(LabelDoubt.districtUncertain));
    });
  });

  group('formatos comuns', () {
    for (final line in [
      'Rua das Flores, 123 - Jardim Exemplo - Sao Paulo/SP - 01310-100',
      'Rua das Flores, 123, Jardim Exemplo, Sao Paulo - SP, CEP 01310-100',
      'Rua das Flores, 123 Bairro: Jardim Exemplo Cidade: Sao Paulo UF: SP CEP: 01310-100',
    ]) {
      test(line, () {
        final a = read([line]);
        expect(
          (a.street, a.number, a.complement, a.district, a.city, a.state, a.postalCode),
          ('Rua das Flores', '123', '', 'Jardim Exemplo', 'Sao Paulo', 'SP', '01310100'),
        );
      });
    }
    test('uma linha com complemento', () {
      final a = read(['Rua das Flores, 123, Apto 45 - Centro - Santos/SP']);
      expect((a.number, a.complement, a.district, a.city), ('123', 'Apto 45', 'Centro', 'Santos'));
    });
    for (final line in ['Sao Paulo SP', 'Sao Paulo, SP', 'Cidade: Sao Paulo - SP', 'Cidade/UF: Sao Paulo/SP']) {
      test(line, () {
        final a = read(['Rua das Flores, 123', 'Centro', line, '01310-100']);
        expect((a.district, a.city, a.state), ('Centro', 'Sao Paulo', 'SP'));
      });
    }
    test('estado por extenso vira sigla; estado desconhecido vira dúvida', () {
      expect(read(['Rua A, 1', 'Cidade: Sao Paulo', 'Estado: São Paulo']).state, 'SP');
      final r = parseLabel(['DESTINATARIO', 'Rua A, 1', 'Cidade: Teste', 'Estado: Xyz']).recipient!;
      expect(r.input.state, '');
      expect(r.doubts, contains(LabelDoubt.localityMissing));
    });
    test('"Número: 123 Apto 4" separa o complemento', () {
      final a = read(['Rua A', 'Número: 123 Apto 4', 'Campinas - SP']);
      expect((a.number, a.complement), ('123', 'Apto 4'));
    });
  });
}
