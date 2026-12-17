import 'package:delivery_intelligence/core/session/token_store.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/app_harness.dart';
import '../support/fake_adapter.dart';

void main() {
  testWidgets('início mostra o plano da conta e relê ao trocar de sessão', (tester) async {
    final store = InMemoryTokenStore(testTokens);
    var plan = 'Gratuito';
    final server = await pumpApp(
      tester,
      store: store,
      server: (_) async => jsonBody(200, {
        'plan': {'code': 'FREE', 'name': plan},
      }),
    );
    expect(find.text('Gratuito'), findsOneWidget);
    expect(server.requests.single.path, '/api/v1/me/entitlements');

    plan = 'Conta B';
    await store.start(const SessionTokens(accessToken: 'b', refreshToken: 'rb'));
    await tester.pumpAndSettle();
    expect(find.text('Gratuito'), findsNothing);
    expect(find.text('Conta B'), findsOneWidget);
    expect(server.requests, hasLength(2));
  });
}
