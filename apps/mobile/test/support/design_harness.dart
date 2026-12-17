import 'package:delivery_intelligence/core/design/design.dart';
import 'package:delivery_intelligence/l10n/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Monta um widget com o tema do design system, pt-BR e tamanho de tela controlado.
Future<void> pumpDesign(
  WidgetTester tester,
  Widget child, {
  Brightness brightness = Brightness.light,
  Size size = const Size(390, 844),
  double textScale = 1,
  bool scroll = true,
}) async {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  await tester.pumpWidget(
    MaterialApp(
      theme: brightness == Brightness.light ? TdThemes.light() : TdThemes.dark(),
      locale: const Locale('pt', 'BR'),
      localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
      supportedLocales: AppLocalizations.supportedLocales,
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: SafeArea(
          child: scroll ? SingleChildScrollView(padding: const EdgeInsets.all(TdSpace.screen), child: child) : child,
        ),
      ),
    ),
  );
  await tester.pump();
}
