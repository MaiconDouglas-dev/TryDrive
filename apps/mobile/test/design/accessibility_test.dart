import 'package:delivery_intelligence/app/routes.dart';
import 'package:delivery_intelligence/core/design/design.dart';
import 'package:delivery_intelligence/features/dev_tools/component_catalog_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../support/app_harness.dart';
import '../support/design_harness.dart';

/// Diretrizes automáticas do Flutter (área de toque, rótulos, contraste de texto) e larguras de referência.
void main() {
  const widths = [320.0, 360.0, 375.0, 390.0, 412.0, 430.0];

  for (final brightness in Brightness.values) {
    testWidgets('catálogo atende às diretrizes de acessibilidade (${brightness.name})', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpDesign(tester, const CatalogContent(), brightness: brightness, scroll: false);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      semantics.dispose();
    });
  }

  for (final brightness in Brightness.values) {
    testWidgets('tela de entrar atende às diretrizes de acessibilidade (${brightness.name})', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpApp(tester, brightness: brightness, overrides: [followSystemTheme]);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      semantics.dispose();
    });
  }

  for (final width in widths) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('catálogo sem overflow em ${width.toInt()} pt, texto ${scale}x', (tester) async {
        await pumpDesign(tester, const CatalogContent(), size: Size(width, 700), textScale: scale, scroll: false);
        final list = find.byType(Scrollable).first;
        await tester.scrollUntilVisible(find.text('Abrir painel inferior'), 400, scrollable: list);
        expect(tester.takeException(), isNull);
      });

      testWidgets('telas de conta sem overflow em ${width.toInt()} pt, texto ${scale}x', (tester) async {
        await pumpApp(tester, size: Size(width, 640), textScale: scale);
        expect(tester.takeException(), isNull);
        expect(find.text('Esqueci minha senha'), findsOneWidget);
        for (final route in [AppRoutes.register, AppRoutes.forgotPassword, AppRoutes.resetPassword]) {
          GoRouter.of(tester.element(find.byType(Scaffold).last)).go(route);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: route);
        }
      });
    }
  }

  testWidgets('teclado aberto não sobrepõe campos (viewInsets)', (tester) async {
    tester.view.viewInsets = const FakeViewPadding(bottom: 300 * 3);
    await pumpDesign(
      tester,
      const Column(
        children: [
          TdTextField(label: 'E-mail'),
          SizedBox(height: 400),
          TdPasswordField(label: 'Senha'),
        ],
      ),
      size: const Size(360, 640),
    );
    expect(tester.takeException(), isNull);
  });
}
