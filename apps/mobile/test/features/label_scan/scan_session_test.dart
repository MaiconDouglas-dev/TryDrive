import 'package:delivery_intelligence/core/api/api_providers.dart';
import 'package:delivery_intelligence/core/session/token_store.dart';
import 'package:delivery_intelligence/features/address_entry/application/address_entry_controller.dart';
import 'package:delivery_intelligence/features/address_entry/domain/address_input.dart';
import 'package:delivery_intelligence/features/address_entry/domain/correction_match.dart';
import 'package:delivery_intelligence/features/label_scan/application/scan_session.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Sessão de leitura contínua (CTO REVIEW 013, B). Dados sintéticos.
AddressInput parcel(int n, {String complement = ''}) =>
    AddressInput(street: 'Rua Teste', number: '$n', complement: complement, city: 'Cidade Teste', state: 'SP');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ProviderContainer container;
  late InMemoryTokenStore store;

  setUp(() async {
    store = InMemoryTokenStore(const SessionTokens(accessToken: 'a', refreshToken: 'ra'));
    container = ProviderContainer(overrides: [tokenStoreProvider.overrideWithValue(store)]);
    container.listen(scanSessionProvider, (_, _) {});
    container.listen(addressEntryProvider, (_, _) {});
    await pumpEventQueue(); // o app lê se há confirmação sem resultado antes de aceitar endereços (US-1220)
  });
  tearDown(() => container.dispose());

  ScanSession session() => container.read(scanSessionProvider.notifier);
  AddressEntryController draft() => container.read(addressEntryProvider.notifier);
  List<String> lines() => container.read(addressEntryProvider).preview.lines.map((l) => l.text).toList();

  test('duas linhas anteriores + três leituras − uma desfeita = quatro, em ordem; integra uma vez só', () {
    draft().setText('Rua Antiga, 1\nRua Antiga, 2');
    for (final n in [10, 20, 30]) {
      expect(session().add(parcel(n)), isTrue);
    }
    session().undo();
    expect(lines(), hasLength(2), reason: 'separada do rascunho até integrar');
    expect(session().integrate(), isTrue);
    expect(session().integrate(), isTrue);
    expect(lines(), ['Rua Antiga, 1', 'Rua Antiga, 2', parcel(10).toLine(), parcel(20).toLine()]);
  });

  test('desfazer e descartar nunca tocam no rascunho anterior', () {
    draft().setText('Rua Antiga, 1\nRua Antiga, 2');
    session().add(parcel(10));
    for (var i = 0; i < 3; i++) {
      session().undo();
    }
    session().add(parcel(20));
    session().discard();
    expect(session().integrate(), isTrue);
    expect(lines(), ['Rua Antiga, 1', 'Rua Antiga, 2']);
  });

  group('limites do total combinado, sem truncar', () {
    test('500 linhas: a 500ª entra, a 501ª não', () {
      draft().setText([for (var i = 0; i < 498; i++) 'Rua A, $i'].join('\n'));
      expect(session().add(parcel(1)), isTrue);
      expect(session().limitFor(parcel(2)), isNull);
      expect(session().add(parcel(2)), isTrue);
      expect(session().limitFor(parcel(3)), ScanLimit.tooManyLines);
      expect(session().add(parcel(3)), isFalse);
      expect(session().integrate(), isTrue);
      expect(lines(), hasLength(500));
      expect(container.read(addressEntryProvider).preview.canSubmit, isTrue);
    });

    test('50.000 caracteres contam as quebras de linha: exato entra, um a mais não', () {
      final next = parcel(1).toLine().length;
      // Linhas de 249 + quebra = 250 por linha; a última completa o total exato.
      String base(int total) {
        final rest = total - 199 * 250;
        return [for (var i = 0; i < 199; i++) 'x' * 249, 'x' * rest].join('\n');
      }

      draft().setText(base(ImportLimits.maxChars - next - 1));
      expect(session().limitFor(parcel(1)), isNull);
      expect(session().add(parcel(1)), isTrue);
      session().integrate();
      expect(container.read(addressEntryProvider).preview.totalChars, ImportLimits.maxChars);
      draft().setText(base(ImportLimits.maxChars - next));
      expect(session().limitFor(parcel(1)), ScanLimit.tooManyChars);
      expect(session().add(parcel(1)), isFalse);
    });

    test('300 caracteres por linha: exato entra, um a mais não', () {
      final room = ImportLimits.maxLineChars - parcel(1, complement: 'x').toLine().length + 1;
      expect(parcel(1, complement: 'x' * room).toLine(), hasLength(300));
      expect(session().add(parcel(1, complement: 'x' * room)), isTrue);
      expect(session().limitFor(parcel(1, complement: 'x' * (room + 1))), ScanLimit.lineTooLong);
      expect(session().add(parcel(1, complement: 'x' * (room + 1))), isFalse);
    });

    test('plano conta paradas: outra encomenda no mesmo endereço cabe, endereço novo não', () {
      draft().setText('Rua Teste, 1');
      session().add(parcel(2), maxStops: 2);
      expect(session().limitFor(parcel(2, complement: 'apto 9'), maxStops: 2), isNull);
      expect(session().limitFor(parcel(1), maxStops: 2), isNull);
      expect(session().limitFor(parcel(3), maxStops: 2), ScanLimit.planStops);
      expect(session().add(parcel(3), maxStops: 2), isFalse);
      expect(session().limitFor(parcel(3)), isNull, reason: 'sem o limite conhecido, o servidor confere');
    });
  });

  test('troca de conta apaga a sessão', () async {
    session().add(parcel(1));
    await store.start(const SessionTokens(accessToken: 'b', refreshToken: 'rb'));
    expect(container.read(scanSessionProvider), isEmpty);
    expect(container.read(addressEntryProvider).hasDraft, isFalse);
  });

  test('endereço incompleto não entra', () {
    expect(session().add(const AddressInput(street: 'Rua Teste')), isFalse);
  });

  test('mesma entrega: acento, caixa e CEP ausente não escondem a repetição; outro apto é outra entrega', () {
    const a = AddressInput(street: 'Rua São João', number: '10', complement: 'Apto 8', postalCode: '01310-100');
    expect(sameDelivery(a, a.toLine().toUpperCase().replaceAll('SÃO', 'SAO')), isTrue);
    expect(sameDelivery(a, 'Logradouro: Rua São João | Número: 10 | Complemento: apto 8 | Cidade: X | UF: SP'), isTrue);
    expect(sameDelivery(a, a.copyWith(complement: 'Apto 9').toLine()), isFalse);
    expect(sameDelivery(a, 'Rua Sao Joao, 10 - Centro'), isTrue);
    expect(sameDelivery(a, 'Rua Sao Joao, 101'), isFalse);
  });

  // CTO REVIEW 013-R1, item 2: a grafia não pode bloquear outra encomenda no mesmo lugar; excesso certo bloqueia.
  group('mesma parada com grafia diferente', () {
    AddressInput at(
      String street, {
      String number = '45',
      bool noNumber = false,
      String complement = '',
      String city = 'Cidade Teste',
      String state = 'SP',
      String postalCode = '01310-100',
    }) => AddressInput(
      street: street,
      number: number,
      noNumber: noNumber,
      complement: complement,
      city: city,
      state: state,
      postalCode: postalCode,
    );
    ScanLimit? limit(String before, AddressInput next) {
      draft().setText(before);
      return session().limitFor(next, maxStops: 1);
    }

    test('"R. Exemplo" e "Rua Exemplo" com limite 1: avisa a repetição e cabe', () {
      final before = at('R. Exemplo', complement: 'apto 8').toLine();
      expect(limit(before, at('Rua Exemplo', complement: 'apto 8')), isNull);
      expect(session().repeated(at('Rua Exemplo', complement: 'apto 8')), isTrue);
      expect(session().add(at('Rua Exemplo', complement: 'apto 8'), maxStops: 1), isTrue);
      expect(session().integrate(), isTrue);
      expect(lines(), hasLength(2));
    });

    test('outro apartamento no mesmo local cabe e não é repetição', () {
      expect(limit(at('R. Exemplo', complement: 'apto 8').toLine(), at('Rua Exemplo', complement: 'apto 9')), isNull);
      expect(session().repeated(at('Rua Exemplo', complement: 'apto 9')), isFalse);
    });

    for (final (name, before, next) in [
      ('abreviação no nome', at('Av. Dr. Teste'), at('Avenida Doutor Teste')),
      ('partícula a menos', at('Rua das Flores Teste'), at('Rua Flores Teste')),
      ('S/N na mesma rua', at('Rua Exemplo', noNumber: true), at('R. Exemplo', noNumber: true)),
      ('CEP só em um deles', at('Rua Exemplo', postalCode: ''), at('Rua Exemplo')),
      ('mesmo CEP, cidade escrita de outro jeito', at('Rua Exemplo', city: 'S. Teste'), at('Rua Exemplo')),
    ]) {
      test('na dúvida não bloqueia: $name', () => expect(limit(before.toLine(), next), isNull));
    }

    for (final (name, before, next) in [
      ('CEPs distintos', at('Rua Exemplo'), at('Rua Exemplo', postalCode: '20040-002')),
      (
        'cidades distintas sem CEP',
        at('Rua Exemplo', postalCode: ''),
        at('Rua Exemplo', postalCode: '', city: 'Outra'),
      ),
      ('UFs distintas sem CEP', at('Rua Exemplo', postalCode: ''), at('Rua Exemplo', postalCode: '', state: 'RJ')),
      ('S/N e numerado', at('Rua Exemplo', noNumber: true), at('Rua Exemplo')),
      ('via numerada', at('Rua 2'), at('Rua 21')),
      ('via por letra', at('Rua A'), at('Rua B')),
      ('número com letra', at('Rua Exemplo', number: '45A'), at('Rua Exemplo')),
      ('ruas diferentes', at('Rua Exemplo'), at('Rua Modelo')),
    ]) {
      test('lugares certamente diferentes: $name', () {
        expect(limit(before.toLine(), next), ScanLimit.planStops);
        expect(session().repeated(next), isFalse);
      });
    }

    test('entrada colada', () {
      expect(limit('R. Exemplo, 45 - Centro, Cidade Teste - SP, 01310-100', at('Rua Exemplo')), isNull);
      expect(session().repeated(at('Rua Exemplo')), isTrue);
      expect(limit('Rua Exemplo 45 Centro', at('Rua Exemplo')), isNull, reason: 'sem vírgula não dá para ter certeza');
      expect(limit('Rua Exemplo, 45, 20040-002', at('Rua Exemplo')), ScanLimit.planStops);
      expect(limit('Rua Exemplo, 46 - Centro', at('Rua Exemplo')), ScanLimit.planStops);
      expect(limit('Rua Projetada 2, 45', at('Rua Projetada 3')), ScanLimit.planStops);
      expect(limit('Rua Exemplo, 45, Centro - RJ', at('Rua Exemplo', postalCode: '')), ScanLimit.planStops);
    });

    test('uma linha duvidosa não esconde o excesso certo', () {
      draft().setText('Rua Solta 45 Centro\n${at('Rua Exemplo').toLine()}');
      expect(session().limitFor(at('Rua Modelo'), maxStops: 1), ScanLimit.planStops);
    });
  });
}
