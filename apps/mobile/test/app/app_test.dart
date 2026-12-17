import 'package:delivery_intelligence/app/router.dart';
import 'package:delivery_intelligence/app/routes.dart';
import 'package:delivery_intelligence/core/network/api_failure.dart';
import 'package:delivery_intelligence/features/diagnostics/backend_health.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/app_harness.dart';

class _FakeHealth implements BackendHealth {
  _FakeHealth(this.result);
  final HealthResult result;
  @override
  Future<HealthResult> check() async => result;
}

void main() {
  Future<void> openDiagnostics(WidgetTester tester, HealthResult result) async {
    await pumpApp(tester, overrides: [backendHealthProvider.overrideWithValue(_FakeHealth(result))]);
    // Fora do fluxo de autenticação (CTO REVIEW 010, M2): sem botão na entrada; em dev a rota segue acessível.
    expect(find.text('Ferramentas de desenvolvimento'), findsNothing);
    final container = ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
    container.read(routerProvider).go(AppRoutes.devDiagnostics);
    await tester.pumpAndSettle();
  }

  testWidgets('abre em português, na entrada, sem sessão', (tester) async {
    await pumpApp(tester);
    expect(find.text('Esqueci minha senha'), findsOneWidget);
    final context = tester.element(find.byType(Scaffold).first);
    expect(MaterialLocalizations.of(context).okButtonLabel, 'OK'); // workaround de flutter/flutter#191072
    expect(Localizations.localeOf(context).languageCode, 'pt');
  });

  testWidgets('diagnóstico (dev): servidor disponível', (tester) async {
    await openDiagnostics(tester, const HealthUp());
    expect(find.text('Ambiente: dev'), findsOneWidget);
    await tester.tap(find.byKey(const Key('diagnostics.check')));
    await tester.pumpAndSettle();
    expect(find.text('Servidor disponível.'), findsOneWidget);
  });

  testWidgets('diagnóstico (dev): servidor fora do ar com mensagem compreensível', (tester) async {
    await openDiagnostics(tester, const HealthFailed(NetworkFailure()));
    await tester.tap(find.byKey(const Key('diagnostics.check')));
    await tester.pumpAndSettle();
    expect(find.text('Sem conexão com o servidor. Verifique a internet e tente de novo.'), findsOneWidget);
  });
}
