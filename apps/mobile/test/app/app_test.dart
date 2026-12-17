import 'package:delivery_intelligence/app/app.dart';
import 'package:delivery_intelligence/core/api/api_providers.dart';
import 'package:delivery_intelligence/core/config/app_config.dart';
import 'package:delivery_intelligence/features/diagnostics/backend_health.dart';
import 'package:delivery_intelligence/core/network/api_failure.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakeHealth implements BackendHealth {
  _FakeHealth(this.result);
  final HealthResult result;
  @override
  Future<HealthResult> check() async => result;
}

void main() {
  Future<void> pumpApp(WidgetTester tester, HealthResult result) => tester.pumpWidget(
    ProviderScope(
      overrides: [
        appConfigProvider.overrideWithValue(
          AppConfig(environment: AppEnvironment.dev, apiBaseUrl: Uri.parse('http://10.0.2.2:8080')),
        ),
        backendHealthProvider.overrideWithValue(_FakeHealth(result)),
      ],
      child: const DeliveryApp(),
    ),
  );

  testWidgets('abre em português com ambiente e servidor', (tester) async {
    await pumpApp(tester, const HealthUp());
    expect(find.text('Diagnóstico técnico'), findsOneWidget);
    expect(find.text('Ambiente: dev'), findsOneWidget);
    expect(find.text('Servidor: 10.0.2.2'), findsOneWidget);
    // MaterialLocalizations em pt (workaround de flutter/flutter#191072 funcionando)
    final context = tester.element(find.byType(Scaffold));
    expect(MaterialLocalizations.of(context).okButtonLabel, 'OK');
    expect(Localizations.localeOf(context).languageCode, 'pt');
  });

  testWidgets('servidor disponível', (tester) async {
    await pumpApp(tester, const HealthUp());
    await tester.tap(find.byKey(const Key('diagnostics.check')));
    await tester.pumpAndSettle();
    expect(find.text('Servidor disponível.'), findsOneWidget);
  });

  testWidgets('servidor fora do ar mostra mensagem compreensível, sem detalhe técnico', (tester) async {
    await pumpApp(tester, const HealthFailed(NetworkFailure()));
    await tester.tap(find.byKey(const Key('diagnostics.check')));
    await tester.pumpAndSettle();
    expect(find.text('Sem conexão com o servidor. Verifique a internet e tente de novo.'), findsOneWidget);
  });
}
