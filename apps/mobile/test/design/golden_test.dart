@Tags(['golden'])
library;

import 'package:delivery_intelligence/features/dev_tools/component_catalog_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/app_harness.dart';
import '../support/design_harness.dart';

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
      await pumpApp(tester, brightness: brightness, config: prodConfig);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/login_${brightness.name}.png'));
    });
  }
}
