import 'package:delivery_intelligence/features/customer_contact/data/customer_phone_store.dart';
import 'package:delivery_intelligence/features/customer_contact/domain/whatsapp.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('telefone', () {
    test('aceita as formas comuns de celular e fixo do Brasil', () {
      for (final text in ['11912345678', '(11) 91234-5678', '+55 11 91234-5678', '5511912345678', '011 91234 5678']) {
        expect(parseBrazilianPhone(text), '11912345678', reason: text);
      }
      expect(parseBrazilianPhone('(55) 3221-1234'), '5532211234'); // DDD 55, sem código do país
      expect(parseBrazilianPhone('(55) 99123-4567'), '55991234567');
    });

    test('recusa o que não é telefone brasileiro com DDD', () {
      for (final text in ['', '912345678', '11812345678', '01912345678', '+1 415 555 2671', '119123456789', 'abc']) {
        expect(parseBrazilianPhone(text), isNull, reason: text);
      }
    });

    test('mensagem com espaço, acento e & chega inteira', () {
      final uri = whatsAppMessage('11912345678', 'Olá! Estou & chegando');
      expect(uri.scheme, 'whatsapp');
      expect(uri.toString(), isNot(contains('+')));
      expect(uri.queryParameters, {'phone': '5511912345678', 'text': 'Olá! Estou & chegando'});
    });
  });

  group('guardado no aparelho', () {
    final today = DateTime(2026, 12, 28);
    late InMemoryCustomerPhoneStore store;
    setUp(() => store = InMemoryCustomerPhoneStore());

    test('devolve os telefones da mesma conta no mesmo dia', () async {
      await store.save('a', today, 'p1', '11912345678');
      await store.save('a', today, 'p2', '1132211234');
      expect(await store.load('a', today), {'p1': '11912345678', 'p2': '1132211234'});
    });

    test('outra conta ou outro dia não vê, e o registro é apagado', () async {
      for (final (account, day) in [('b', today), ('a', DateTime(2026, 12, 29))]) {
        await store.save('a', today, 'p1', '11912345678');
        expect(await store.load(account, day), isEmpty);
        expect(store.record, isNull);
      }
    });

    test('registro ilegível é apagado', () async {
      for (final record in ['{', '[]', '{"v":9}']) {
        store.record = record;
        expect(await store.load('a', today), isEmpty);
        expect(store.record, isNull);
      }
    });

    test('limpeza: mantém o de hoje, apaga o vencido e, ao sair, apaga tudo', () async {
      await store.save('a', today, 'p1', '11912345678');
      await store.purge(today);
      expect(store.record, isNotNull);
      await store.purge(DateTime(2026, 12, 29));
      expect(store.record, isNull);
      store.save('a', today, 'p1', '11912345678').ignore();
      await store.purge(); // pedida com a gravação ainda na fila
      expect(store.record, isNull);
    });
  });
}
