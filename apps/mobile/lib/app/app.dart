import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/design/design.dart';
import '../l10n/app_localizations.dart';
import 'router.dart';

/// Raiz do app: temas claro/escuro do design system seguindo o sistema, pt-BR e navegação declarativa.
class DeliveryApp extends ConsumerWidget {
  const DeliveryApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
      theme: TdThemes.light(),
      darkTheme: TdThemes.dark(),
      themeMode: ThemeMode.system,
      routerConfig: ref.watch(routerProvider),
      locale: const Locale('pt', 'BR'),
      // Flutter 3.50: montar a lista à mão (flutter/flutter#191072); a gerada não traz MaterialLocalizations em pt.
      localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
      supportedLocales: AppLocalizations.supportedLocales,
      debugShowCheckedModeBanner: false,
    );
  }
}
