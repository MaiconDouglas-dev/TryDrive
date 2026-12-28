import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/design/design.dart';
import '../core/preferences/device_preferences.dart';
import '../core/session/app_session.dart';
import '../features/customer_contact/data/customer_phone_store.dart';
import '../features/label_scan/data/label_scan_device.dart';
import '../features/routes/application/home_providers.dart' show localDayProvider;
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
    // Telefones de clientes valem só no dia e só enquanto a conta está aberta (ADR-0013).
    ref.listenManual(localDayProvider, (_, day) => _purgePhones(day), fireImmediately: true);
    ref.listenManual(appSessionProvider, (_, session) {
      if (session == SessionStatus.unauthenticated || session == SessionStatus.expired) {
        _purgePhones(null);
      }
    });
  }

  /// Se falhar, o registro ainda é recusado e apagado na próxima leitura.
  void _purgePhones(DateTime? day) => ref.read(customerPhoneStoreProvider).purge(day).ignore();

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
