import 'package:delivery_intelligence/core/session/token_store.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_logout_marker.dart';
import '../../support/fake_secure_storage.dart';

/// CTO REVIEW 010, 1.1: logout com falha ao apagar não pode deixar a sessão reaparecer depois que o app reabre, e o
/// resultado só é "completo" quando a limpeza é garantida.
void main() {
  const a = SessionTokens(accessToken: 'access-a', refreshToken: 'refresh-a');
  const b = SessionTokens(accessToken: 'access-b', refreshToken: 'refresh-b');

  test('REPRO: logout offline com falha ao apagar; app reaberto não restaura a sessão', () async {
    final storage = FakeSecureStorage();
    final marker = FakeLogoutMarker();
    final store = SecureTokenStore(storage, marker);
    await store.start(a);
    storage.failDeletes = true;
    expect(await store.clear(), LogoutCleanup.deferred);
    // App encerrado e reaberto: nova instância sobre o mesmo armazenamento.
    final reopened = SecureTokenStore(storage, marker);
    expect(await reopened.read(), isNull);
    expect(reopened.cleanupPending, isTrue);
    expect(await reopened.pendingRevocation(), 'refresh-a', reason: 'para o servidor revogar na próxima abertura');
  });

  test('falha persistente: apagar e gravar falham, a marca externa ainda impede restaurar', () async {
    final storage = FakeSecureStorage();
    final marker = FakeLogoutMarker();
    final store = SecureTokenStore(storage, marker);
    await store.start(a);
    storage
      ..failDeletes = true
      ..failOnWrite = storage.writes + 1;
    expect(await store.clear(), LogoutCleanup.deferred);
    expect(storage.data['session.v1'], contains('access-a'), reason: 'o registro antigo ficou no aparelho');
    final reopened = SecureTokenStore(storage, marker);
    expect(await reopened.read(), isNull);
    expect(await reopened.pendingRevocation(), 'refresh-a');
  });

  test('nada pôde ser gravado: resultado honesto (unverified), sem fingir logout persistente', () async {
    final storage = FakeSecureStorage();
    final marker = FakeLogoutMarker();
    final store = SecureTokenStore(storage, marker);
    await store.start(a);
    marker.failWrites = true;
    storage
      ..failDeletes = true
      ..failOnWrite = storage.writes + 1;
    expect(await store.clear(), LogoutCleanup.unverified);
    expect(await store.read(), isNull, reason: 'nesta execução a sessão já saiu da memória');
  });

  test('limpeza pendente concluída na abertura seguinte: registro e marca apagados', () async {
    final storage = FakeSecureStorage();
    final marker = FakeLogoutMarker();
    final store = SecureTokenStore(storage, marker);
    await store.start(a);
    storage.failDeletes = true;
    await store.clear();
    storage.failDeletes = false;
    final reopened = SecureTokenStore(storage, marker);
    await reopened.read();
    expect(await reopened.completeCleanup(), isTrue);
    expect(storage.data, isEmpty);
    expect(marker.pending, isFalse);
    expect(reopened.cleanupPending, isFalse);
  });

  test('login depois de logout pendente: a sessão nova restaura normalmente', () async {
    final storage = FakeSecureStorage();
    final marker = FakeLogoutMarker();
    final store = SecureTokenStore(storage, marker);
    await store.start(a);
    storage.failDeletes = true;
    await store.clear();
    await store.start(b);
    final reopened = SecureTokenStore(storage, marker);
    expect((await reopened.read())?.tokens.refreshToken, 'refresh-b');
  });

  test('logout normal: completo e sem marca', () async {
    final storage = FakeSecureStorage();
    final marker = FakeLogoutMarker();
    final store = SecureTokenStore(storage, marker);
    await store.start(a);
    expect(await store.clear(), LogoutCleanup.complete);
    expect(storage.data, isEmpty);
    expect(marker.pending, isFalse);
  });

  test('troca de conta com falha ao gravar e ao apagar: a conta anterior não reaparece', () async {
    final storage = FakeSecureStorage();
    final marker = FakeLogoutMarker();
    final store = SecureTokenStore(storage, marker);
    await store.start(a);
    storage
      ..failDeletes = true
      ..failOnWrite = storage.writes + 1;
    await expectLater(store.start(b), throwsA(isA<StateError>()));
    final reopened = SecureTokenStore(storage, marker);
    expect(await reopened.read(), isNull);
  });
}
