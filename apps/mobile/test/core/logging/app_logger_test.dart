import 'package:delivery_intelligence/core/logging/app_logger.dart';
import 'package:delivery_intelligence/core/network/idempotency.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('tokens Bearer e JWT são removidos de texto livre', () {
    const jwt = 'eyJhbGciOiJSUzI1NiJ9.eyJzdWIiOiIxIn0.c2lnbmF0dXJl';
    final text = AppLogger.redactText('Authorization: Bearer abc.def-123 e $jwt');
    expect(text, isNot(contains('abc.def-123')));
    expect(text, isNot(contains(jwt)));
  });

  test('campos sensíveis são mascarados em qualquer profundidade, inclusive endereço e coordenadas', () {
    final redacted = AppLogger.redact({
      'refreshToken': 'r1',
      'password': 'p',
      'text': '#PKG1 Rua X, 10',
      'lines': [
        {'street': 'Rua X', 'number': '10', 'lineNo': 1, 'lat': -22.9},
      ],
      'status': 'QUEUED',
    }) as Map;
    expect(redacted.toString(), isNot(contains('r1')));
    expect(redacted.toString(), isNot(contains('Rua X')));
    expect(redacted.toString(), isNot(contains('-22.9')));
    expect(redacted['status'], 'QUEUED');
    expect(((redacted['lines'] as List).first as Map)['lineNo'], 1);
  });

  test('caminho registrado nunca inclui a query', () {
    expect(AppLogger.safePath(Uri.parse('https://api.test/api/v1/routes?from=2026-01-01')), '/api/v1/routes');
  });

  test('chave de idempotência atende ao formato do backend e não se repete', () {
    final keys = {for (var i = 0; i < 1000; i++) newIdempotencyKey()};
    expect(keys, hasLength(1000));
    expect(keys.every((k) => RegExp(r'^[a-f0-9]{32}$').hasMatch(k)), isTrue);
  });
}
