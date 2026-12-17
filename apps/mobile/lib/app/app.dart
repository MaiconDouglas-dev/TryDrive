import 'package:material_ui/material_ui.dart';

import '../features/diagnostics/diagnostics_screen.dart';
import '../l10n/app_localizations.dart';

/// Raiz do app. Tema provisório (sem identidade visual definitiva, que depende de aprovação).
class DeliveryApp extends StatelessWidget {
  const DeliveryApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
      theme: ThemeData(colorSchemeSeed: Colors.blueGrey),
      locale: const Locale('pt', 'BR'),
      // Flutter 3.50: montar a lista à mão (flutter/flutter#191072); a gerada não traz MaterialLocalizations em pt.
      localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
      supportedLocales: AppLocalizations.supportedLocales,
      home: const DiagnosticsScreen(),
    );
  }
}
