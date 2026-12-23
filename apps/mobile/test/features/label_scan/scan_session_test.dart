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

  setUp(() {
    store = InMemoryTokenStore(const SessionTokens(accessToken: 'a', refreshToken: 'ra'));
    container = ProviderContainer(overrides: [tokenStoreProvider.overrideWithValue(store)]);
    container.listen(scanSessionProvider, (_, _) {});
    container.listen(addressEntryProvider, (_, _) {});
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
}
