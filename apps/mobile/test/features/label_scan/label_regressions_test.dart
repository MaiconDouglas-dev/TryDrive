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

  group('CTO 012-R1, item 1: dados pessoais na linha do endereço', () {
    test('CPF na linha da rua não entra no complemento', () {
      final a = read(['Rua Exemplo, 45, CPF 000.000.000-00', 'Cidade Teste - SP']);
      expect(a.street, 'Rua Exemplo');
      expect(a.number, '45');
      expect(a.complement, isEmpty);
      expect(a.toLine(), isNot(contains('000.000.000-00')));
    });

    test('preserva o apartamento e descarta o telefone na mesma linha', () {
      final a = read(['Rua Exemplo, 45, apto 8, Tel: (00) 90000-0000', 'Cidade Teste - SP']);
      expect(a.complement, 'apto 8');
      expect(a.toLine(), isNot(contains('90000-0000')));
    });

    test('nome solto não vira bairro confirmado automaticamente', () {
      final a = read(['Rua Exemplo, 45', 'Maria Sintetica', 'Cidade Teste - SP']);
      expect(a.toLine(), isNot(contains('Maria Sintetica')));
    });

    for (final line in [
      'Rua Exemplo, 45 apto 8 CPF 000.000.000-00',
      'Rua Exemplo 45 apto 8 Tel (00) 90000-0000',
      'Rua Exemplo, 45, apto 8, 00 90000-0000',
      'Rua Exemplo, 45, apto 8 CPF: 00000000000',
      'Rua Exemplo, 45, apto 8, CNPJ 00.000.000/0000-00',
      'Rua Exemplo, 45, apto 8, maria@exemplo.test',
      'Rua Exemplo, 45, apto 8 e-mail: maria@exemplo.test',
      'Rua Exemplo, 45 A/C Maria Sintetica, apto 8',
      'Rua Exemplo, 45, A/C Maria Sintetica apto 8',
      'Rua Exemplo, 45, apto 8, Obs: portao azul, chamar Maria Sintetica',
      'Rua Exemplo, 45, apto 8 Contato: Maria Sintetica',
      'Rua Exemplo, 45, apto 8, Nome: Maria Sintetica',
      'Rua Exemplo, 45, apto 8, Maria Sintetica',
      'Rua Exemplo, 45, apto 8 Maria Sintetica',
    ]) {
      test('"$line": só o endereço fica', () {
        final a = read([line, 'Cidade Teste - SP', '01310-100']);
        expect((a.street, a.number, a.complement, a.district), ('Rua Exemplo', '45', 'apto 8', ''));
        expect((a.city, a.state, a.postalCode), ('Cidade Teste', 'SP', '01310100'));
      });
    }

    test('campos rotulados com dado pessoal na mesma linha', () {
      final a = read([
        'Rua Exemplo, 45', 'Complemento: apto 8 Tel: (00) 90000-0000', 'Bairro: Pinheiros A/C Maria Sintetica', //
        'Cidade: Cidade Teste CPF: 000.000.000-00', 'UF: SP',
      ]);
      expect((a.complement, a.district, a.city, a.state), ('apto 8', 'Pinheiros', 'Cidade Teste', 'SP'));
    });

    test('ruas com nome de pessoa e bairros identificados são preservados', () {
      for (final district in ['Jardim Exemplo', 'Vila Maria', 'Centro', 'Bairro: Maria Goretti', 'Santa Teste']) {
        final a = read(['Rua Maria Sintetica, 45', district, 'Cidade Teste - SP']);
        expect((a.street, a.number), ('Rua Maria Sintetica', '45'));
        expect(a.district, district.replaceFirst('Bairro: ', ''));
      }
      expect(read(['Avenida Tel Aviv, 45', 'Cidade Teste - SP']).street, 'Avenida Tel Aviv');
    });

    test('bairro sem palavra conhecida fica como dúvida, com o trecho para a pessoa decidir', () {
      final r = parseLabel(['DESTINATARIO', 'Rua Exemplo, 45', 'Pinheiros', 'Cidade Teste - SP']).recipient!;
      expect(r.input.district, '');
      expect(r.doubts, contains(LabelDoubt.districtUncertain));
      expect(r.uncertain, ['Pinheiros']);
    });

    test('"Rua Projetada 2, 145"', () {
      final a = read(['Rua Projetada 2, 145', 'Cidade Teste - SP']);
      expect((a.street, a.number, a.complement), ('Rua Projetada 2', '145', ''));
    });

    test('documento entre os marcadores não parece etiqueta de duas colunas', () {
      final r = parseLabel(['REMETENTE', 'CNPJ 00.000.000/0000-00', 'DESTINATARIO', 'Rua A, 1', 'Cidade Teste - SP']);
      expect(r.columns, isFalse);
      expect(r.recipient?.input.city, 'Cidade Teste');
    });
  });

  group('CTO 013-A: complemento rotulado com nome junto', () {
    LabelAddress scan(String complement) => parseLabel([
      'DESTINATARIO', 'Rua Exemplo, 45', complement, 'Bairro: Pinheiros', 'Cidade Teste - SP', '01310-100', //
    ]).recipient!;

    for (final line in [
      'Complemento: apto 8 Maria Sintetica',
      'Complemento: apto 8, Maria Sintetica',
      'Compl.: apto 8 Maria Sintetica',
      'Compl: apto 8, Maria Sintetica',
      'Compl. apto 8 Maria Sintetica',
      'Complemento apto 8, Maria Sintetica',
    ]) {
      test('"$line": o apto fica e o resto vira pergunta', () {
        final a = scan(line);
        expect(a.input.complement, 'apto 8');
        expect(a.input.district, 'Pinheiros');
        expect(a.input.toLine(), isNot(contains('Maria')));
        expect(a.uncertain, ['Maria Sintetica']);
        expect(a.doubts, contains(LabelDoubt.districtUncertain));
      });
    }

    for (final value in ['apto 8 bloco B', 'apto 8, bloco B', 'Edifício Horizonte', 'casa fundos', 'apto 8']) {
      test('"$value" continua inteiro, sem dúvida', () {
        final a = scan('Complemento: $value');
        expect(a.input.complement, value);
        expect(a.uncertain, isEmpty);
        expect(a.doubts, isEmpty);
      });
    }

    test('complemento só com um nome: fica vazio e pergunta', () {
      final a = scan('Complemento: Maria Sintetica');
      expect(a.input.complement, '');
      expect(a.uncertain, ['Maria Sintetica']);
    });

    test('rua numerada não muda', () {
      final r = parseLabel(['DESTINATARIO', 'Rua 10, 250', 'Complemento: apto 8 Maria Sintetica', 'Goiania - GO']);
      final a = r.recipient!.input;
      expect((a.street, a.number, a.complement), ('Rua 10', '250', 'apto 8'));
    });
  });
}
