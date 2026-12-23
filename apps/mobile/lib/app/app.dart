import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/design/design.dart';
import '../core/preferences/device_preferences.dart';
import '../features/label_scan/data/label_scan_device.dart';
import '../l10n/app_localizations.dart';
import 'router.dart';

/// Raiz do app: temas do design system (sistema, claro ou escuro, escolha do aparelho), pt-BR e navegação declarativa.
class DeliveryApp extends ConsumerStatefulWidget {
  const DeliveryApp({super.key});

  @override
  ConsumerState<DeliveryApp> createState() => _DeliveryAppState();
}

class _DeliveryAppState extends ConsumerState<DeliveryApp> {
  @override
  void initState() {
    super.initState();
    // App encerrado no meio de uma leitura: a foto da etiqueta não espera a próxima leitura para ser apagada.
    ref.read(labelOcrProvider).purgeCaptures();
  }

  @override
  Widget build(BuildContext context) {
    final preferences = ref.watch(devicePreferencesProvider);
    return MaterialApp.router(
      onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
      theme: TdThemes.light(),
      darkTheme: TdThemes.dark(),
      themeMode: preferences.theme,
      builder: (context, child) => TdHapticsScope(enabled: preferences.haptics, child: child!),
      routerConfig: ref.watch(routerProvider),
      locale: const Locale('pt', 'BR'),
      // Flutter 3.50: montar a lista à mão (flutter/flutter#191072); a gerada não traz MaterialLocalizations em pt.
      localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
      supportedLocales: AppLocalizations.supportedLocales,
      debugShowCheckedModeBanner: false,
    );
  }
}
