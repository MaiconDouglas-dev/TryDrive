import 'package:delivery_intelligence/core/session/token_store.dart';

/// Marca de logout pendente em memória, com falha programável.
class FakeLogoutMarker implements LogoutMarker {
  bool pending = false;
  bool failWrites = false;

  @override
  Future<bool> isPending() async => pending;

  @override
  Future<void> setPending() async {
    if (failWrites) throw StateError('falha ao gravar marca');
    pending = true;
  }

  @override
  Future<void> clearPending() async {
    if (failWrites) throw StateError('falha ao gravar marca');
    pending = false;
  }
}
