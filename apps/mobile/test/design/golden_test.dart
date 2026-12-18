@Tags(['golden'])
library;

import 'package:delivery_intelligence/app/router.dart';
import 'package:delivery_intelligence/core/session/token_store.dart';
import 'package:delivery_intelligence/features/dev_tools/component_catalog_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/app_harness.dart';
import '../support/design_harness.dart';
import '../support/fake_adapter.dart';

/// Imagens de referência do catálogo (claro/escuro): fixam layout, cores, raios e estados. O texto aparece como
/// blocos (fonte de teste do Flutter); a leitura real fica nas capturas do emulador/simulador.
/// Gerar e comparar no macOS. Atualizar: flutter test --tags golden --update-goldens.
void main() {
  for (final brightness in Brightness.values) {
    testWidgets('catálogo ${brightness.name}', (tester) async {
      await pumpDesign(
        tester,
        const CatalogContent(),
        brightness: brightness,
        size: const Size(390, 2600),
        scroll: false,
      );
      await tester.pump(const Duration(milliseconds: 400)); // indicadores giram sem parar: quadro fixo
      await expectLater(find.byType(CatalogContent), matchesGoldenFile('goldens/catalog_${brightness.name}.png'));
    });
  }

  for (final brightness in Brightness.values) {
    testWidgets('entrar ${brightness.name}', (tester) async {
      await pumpApp(tester, brightness: brightness, config: prodConfig, overrides: [followSystemTheme]);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/login_${brightness.name}.png'));
    });
  }

  for (final brightness in Brightness.values) {
    testWidgets('ajustes ${brightness.name}', (tester) async {
      await pumpApp(
        tester,
        brightness: brightness,
        overrides: [followSystemTheme],
        config: prodConfig,
        store: InMemoryTokenStore(testTokens),
        size: const Size(390, 1500),
        server: (request) async => switch (request.path) {
          '/api/v1/me/entitlements' => jsonBody(200, {
            'plan': {'name': 'Gratuito'},
          }),
          '/api/v1/me' => jsonBody(200, {'navApp': 'WAZE', 'version': 1}),
          _ => empty(204),
        },
      );
      ProviderScope.containerOf(tester.element(find.byType(Scaffold).first)).read(routerProvider).go('/settings');
      await tester.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/settings_${brightness.name}.png'));
    });
  }
}
