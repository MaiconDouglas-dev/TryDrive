import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_providers.dart';
import '../../../core/api/generated/delivery_api.dart';
import 'account_repository.dart';

/// Dados de Ajustes, carregados só quando a tela abre (autoDispose) e descartados ao sair ou trocar de conta
/// (observam a geração da sessão). Sem repetição no Riverpod: as repetições ficam limitadas no Dio.
final accountSummaryProvider = FutureProvider.autoDispose<AccountSummary>(retry: _noRetry, (ref) {
  ref.watch(sessionGenerationProvider);
  return ref.watch(accountRepositoryProvider).summary();
});

final profileProvider = FutureProvider.autoDispose<ProfileResponse>(retry: _noRetry, (ref) {
  ref.watch(sessionGenerationProvider);
  return ref.watch(accountRepositoryProvider).profile();
});

final sessionsProvider = FutureProvider.autoDispose<List<SessionView>>(retry: _noRetry, (ref) {
  ref.watch(sessionGenerationProvider);
  return ref.watch(accountRepositoryProvider).sessions();
});

final signInMethodsProvider = FutureProvider.autoDispose<SignInMethods>(retry: _noRetry, (ref) {
  ref.watch(sessionGenerationProvider);
  return ref.watch(accountRepositoryProvider).signInMethods();
});

Duration? _noRetry(int retryCount, Object error) => null;
