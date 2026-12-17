import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_providers.dart';

/// Nome do plano da conta logada (`GET /me/entitlements`, rota protegida). Observa a geração da sessão: ao sair ou
/// trocar de conta o valor da conta anterior é descartado e um pedido dela que chegue atrasado é recusado pelo
/// interceptor (CTO REVIEW 009, M3).
final currentPlanProvider = FutureProvider.autoDispose<String?>(retry: _noRetry, (ref) async {
  ref.watch(sessionGenerationProvider);
  final entitlements = await ref.watch(deliveryApiProvider).entitlement.entitlementMine();
  return entitlements.plan?.name;
});

/// As repetições ficam no Dio (`RetryInterceptor`, limitadas); o Riverpod 3 repetiria de novo até 10 vezes.
Duration? _noRetry(int retryCount, Object error) => null;
