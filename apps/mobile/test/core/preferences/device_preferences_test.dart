import 'package:delivery_intelligence/core/preferences/device_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Preferences extends Mock implements SharedPreferencesAsync {}

void main() {
  for (final (saved, expected) in [
    (null, ThemeMode.light),
    ('desconhecido', ThemeMode.light),
    ('light', ThemeMode.light),
    ('dark', ThemeMode.dark),
    ('system', ThemeMode.system),
  ]) {
    test('tema salvo $saved inicia em ${expected.name}', () async {
      final preferences = _Preferences();
      when(() => preferences.getString('prefs.theme')).thenAnswer((_) async => saved);
      when(() => preferences.getBool('prefs.haptics')).thenAnswer((_) async => false);

      final loaded = await SharedDevicePreferencesStore(preferences).load();

      expect(loaded.theme, expected);
      expect(loaded.haptics, isFalse);
    });
  }
}
