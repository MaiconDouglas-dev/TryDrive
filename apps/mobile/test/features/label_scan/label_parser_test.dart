import 'package:delivery_intelligence/features/label_scan/domain/label_parser.dart';
import 'package:flutter_test/flutter_test.dart';

/// Etiquetas sintéticas (endereços de teste, nomes e documentos fictícios), como o OCR as devolve: uma linha por
/// linha impressa, de cima para baixo.
void main() {
  test('destinatário e remetente: escolhe o destinatário marcado e descarta nome, CPF e telefone', () {
    final reading = parseLabel([
      'REMETENTE',
      'Loja Sintética Ltda',
      'Av. Industrial, 500',
      'Distrito Teste - Campinas/SP',
      'CEP 13050-000',
      'DESTINATÁRIO',
      'Fulano de Teste',
      'CPF: 123.456.789-09',
      'Rua das Flores, 123, Apto 45',
      'Jardim Exemplo',
      'São Paulo - SP',
      'CEP: 01310-100',
      'Tel: (11) 98765-4321',
    ]);
    expect(reading.addresses, hasLength(2));
    final r = reading.recipient!;
    expect(r.role, LabelRole.recipient);
    expect(r.input.street, 'Rua das Flores');
    expect(r.input.number, '123');
    expect(r.input.complement, 'Apto 45');
    expect(r.input.district, 'Jardim Exemplo');
    expect(r.input.city, 'São Paulo');
    expect(r.input.state, 'SP');
    expect(r.input.postalCode, '01310100');
    expect(r.doubts, isEmpty);
    final line = r.input.toLine();
    expect(line, isNot(contains('Fulano')));
    expect(line, isNot(contains('123.456')));
    expect(line, isNot(contains('98765')));
    final sender = reading.addresses.firstWhere((a) => a.role == LabelRole.sender);
    expect(sender.input.district, 'Distrito Teste');
    expect(sender.input.city, 'Campinas');
  });

  test('dois endereços sem marcação: nunca escolhe em silêncio', () {
    final reading = parseLabel([
      'Rua A, 10',
      'Centro',
      'Campinas - SP 13010-000',
      'Rua B, 20',
      'Centro',
      'Campinas - SP 13010-001',
    ]);
    expect(reading.addresses, hasLength(2));
    expect(reading.recipient, isNull);
    expect(reading.needsChoice, isTrue);
  });

  test('só o remetente marcado e um endereço sem marcação: pede escolha', () {
    final reading = parseLabel([
      'Remetente: Loja Teste',
      'Rua Origem, 1',
      'Santos - SP',
      'Rua Destino, 2',
      'Santos - SP',
    ]);
    expect(reading.needsChoice, isTrue);
  });

  test('S/N, complemento, bairro e município preservados; CEP incompleto não é inventado', () {
    final reading = parseLabel([
      'Destinatário: Pessoa Teste',
      'Estrada do Sítio, S/N',
      'Casa 2 Fundos',
      'Bairro: Zona Rural',
      'Município: Cidade Teste',
      'UF: MG',
      'CEP: 3740',
    ]);
    final r = reading.recipient!;
    expect(r.input.noNumber, isTrue);
    expect(r.input.number, '');
    expect(r.input.complement, 'Casa 2 Fundos');
    expect(r.input.district, 'Zona Rural');
    expect(r.input.city, 'Cidade Teste');
    expect(r.input.state, 'MG');
    expect(r.input.postalCode, '');
    expect(r.doubts, {LabelDoubt.postalCodeIncomplete});
  });

  test('número colado ao logradouro e sufixo de número', () {
    final r = parseLabel(['Rua das Palmeiras 45B', 'Vila Teste', 'Sorocaba/SP', '18000-000']).recipient!;
    expect(r.input.street, 'Rua das Palmeiras');
    expect(r.input.number, '45B');
    expect(r.input.district, 'Vila Teste');
    expect(r.input.city, 'Sorocaba');
    expect(r.input.postalCode, '18000000');
  });

  test('sem número, sem CEP e sem cidade: dúvidas explícitas', () {
    final r = parseLabel(['Para: Teste', 'Avenida Sem Número']).recipient!;
    expect(r.doubts, {LabelDoubt.numberMissing, LabelDoubt.postalCodeMissing, LabelDoubt.localityMissing});
    expect(r.input.validate(), isNotEmpty, reason: 'o formulário exige completar antes de adicionar');
  });

  test('ordem embaralhada (foto girada lida fora de ordem): nunca escolhe o destinatário em silêncio', () {
    // Saída real do OCR para a etiqueta sintética girada 90°, antes da ordenação pela direção do texto.
    final reading = parseLabel([
      'CEP: 01310-100',
      'São Paulo - SP',
      'Jardim Exemplo',
      'Fulano de Teste',
      'DESTINATÁRIO',
      'CEP 13050-000',
      'Campinas - SP',
      'Av. Industrial, 500',
      'Loja Sintetica Ltda',
      'Tel: (11) 98765-4321',
      'CPF: 123.456.789-09',
      'Rua das Flores, 123, Apto 45',
    ]);
    expect(reading.recipient, isNull);
    expect(reading.needsChoice, isTrue);
  });

  test('imagem ilegível ou sem endereço', () {
    expect(parseLabel([]).unreadable, isTrue);
    expect(parseLabel(['%%% ###', 'Fragil', 'Peso 2kg']).unreadable, isTrue);
  });

  test('"Para" não confunde Paraná nem nomes de rua', () {
    final r = parseLabel(['Rua Paranaguá, 9', 'Curitiba - PR', '80000-000']).recipient!;
    expect(r.role, LabelRole.unknown);
    expect(r.input.street, 'Rua Paranaguá');
    expect(r.input.state, 'PR');
  });
}
