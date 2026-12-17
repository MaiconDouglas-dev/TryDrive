import 'package:delivery_intelligence/core/api/api_providers.dart';
import 'package:delivery_intelligence/core/session/token_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// CTO REVIEW 009, M3: provider com dados do usuário que observa a geração é refeito no logout e na troca de conta.
void main() {
  test('provider de dados do usuário é refeito a cada troca de sessão', () async {
    final store = InMemoryTokenStore();
    final container = ProviderContainer(overrides: [tokenStoreProvider.overrideWithValue(store)]);
    addTearDown(container.dispose);
    var builds = 0;
    final userData = Provider<int>((ref) {
      ref.watch(sessionGenerationProvider);
      return ++builds;
    });
    final sub = container.listen(userData, (_, _) {});
    addTearDown(sub.close);

    expect(container.read(userData), 1);
    await store.start(const SessionTokens(accessToken: 'a', refreshToken: 'ra'));
    expect(container.read(userData), 2);
    await store.clear();
    await store.start(const SessionTokens(accessToken: 'b', refreshToken: 'rb'));
    expect(container.read(userData), isNot(2));
    expect(container.read(sessionGenerationProvider), store.generation);
  });
}
