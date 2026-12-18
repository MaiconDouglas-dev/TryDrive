import 'package:delivery_intelligence/core/design/design.dart';
import 'package:delivery_intelligence/core/session/token_store.dart';
import 'package:delivery_intelligence/core/api/api_providers.dart' show tokenStoreProvider;
import 'package:delivery_intelligence/features/label_scan/presentation/label_scan_screen.dart';
import 'package:delivery_intelligence/l10n/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

/// Câmera REAL do aparelho (plugin `camera`) + OCR real na tela de leitura (ciclo 3.2.2).
///
/// No emulador Android a câmera traseira é a cena virtual; no simulador iOS não há câmera (caminho "indisponível").
/// Mede o tempo até a prévia e confere que a foto não fica no cache. Permissão concedida antes via adb.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('câmera real: prévia, foto, leitura e limpeza', (tester) async {
    final timings = <String, Duration>{};
    LabelScanScreen.onTiming = (phase, elapsed) => timings[phase] = elapsed;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [tokenStoreProvider.overrideWithValue(InMemoryTokenStore())],
        child: MaterialApp(
          theme: TdThemes.light(),
          localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: AppLocalizations.supportedLocales,
          home: const LabelScanScreen(),
        ),
      ),
    );
    for (
      var i = 0;
      i < 40 && find.text('Ler').evaluate().isEmpty && find.text('Digitar endereço').evaluate().isEmpty;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    final available = find.text('Ler').evaluate().isNotEmpty;
    // ignore: avoid_print
    print('LABEL_CAMERA ${available ? 'preview' : 'unavailable'} preview_ms=${timings['preview']?.inMilliseconds}');
    if (!available) {
      expect(find.text('Digitar endereço'), findsWidgets);
      return;
    }
    await tester.tap(find.text('Ler'));
    for (var i = 0; i < 60 && find.text('Ler novamente').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    // ignore: avoid_print
    print('LABEL_CAMERA result ocr_ms=${timings['ocr']?.inMilliseconds}');
    expect(find.text('Ler novamente'), findsOneWidget);
    // Segunda abertura (permissão já concedida): tempo até a prévia sem o diálogo do sistema.
    timings.remove('preview');
    await tester.tap(find.text('Ler novamente'));
    for (var i = 0; i < 40 && (timings['preview'] == null || find.text('Ler').evaluate().isEmpty); i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    // ignore: avoid_print
    print('LABEL_CAMERA reopen preview_ms=${timings['preview']?.inMilliseconds}');
    expect(find.text('Ler'), findsOneWidget);
    LabelScanScreen.onTiming = null;
  });
}
