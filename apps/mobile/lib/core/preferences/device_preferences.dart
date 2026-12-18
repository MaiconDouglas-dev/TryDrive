import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:shared_preferences/shared_preferences.dart';

/// Preferências deste aparelho (não da conta): tema e vibração. Ficam no armazenamento comum do app, porque não são
/// dados sensíveis, e não vão para o servidor. Preferências da conta (nome, app de navegação) ficam em `/me`.
class DevicePreferences {
  const DevicePreferences({this.theme = defaultTheme, this.haptics = true});

  static const defaultTheme = ThemeMode.light;

  final ThemeMode theme;
  final bool haptics;

  DevicePreferences copyWith({ThemeMode? theme, bool? haptics}) =>
      DevicePreferences(theme: theme ?? this.theme, haptics: haptics ?? this.haptics);

  @override
  bool operator ==(Object other) => other is DevicePreferences && other.theme == theme && other.haptics == haptics;

  @override
  int get hashCode => Object.hash(theme, haptics);
}

/// Onde as preferências do aparelho ficam guardadas.
abstract interface class DevicePreferencesStore {
  Future<DevicePreferences> load();
  Future<void> save(DevicePreferences preferences);
}

class SharedDevicePreferencesStore implements DevicePreferencesStore {
  SharedDevicePreferencesStore([SharedPreferencesAsync? preferences])
    : _preferences = preferences ?? SharedPreferencesAsync();

  static const _themeKey = 'prefs.theme';
  static const _hapticsKey = 'prefs.haptics';

  final SharedPreferencesAsync _preferences;

  @override
  Future<DevicePreferences> load() async {
    final theme = await _preferences.getString(_themeKey);
    final haptics = await _preferences.getBool(_hapticsKey);
    return DevicePreferences(
      theme: ThemeMode.values.where((mode) => mode.name == theme).firstOrNull ?? DevicePreferences.defaultTheme,
      haptics: haptics ?? true,
    );
  }

  @override
  Future<void> save(DevicePreferences preferences) async {
    await _preferences.setString(_themeKey, preferences.theme.name);
    await _preferences.setBool(_hapticsKey, preferences.haptics);
  }
}

class InMemoryDevicePreferencesStore implements DevicePreferencesStore {
  InMemoryDevicePreferencesStore([this.saved = const DevicePreferences()]);

  DevicePreferences saved;
  bool failWrites = false;

  @override
  Future<DevicePreferences> load() async => saved;

  @override
  Future<void> save(DevicePreferences preferences) async {
    if (failWrites) {
      throw StateError('armazenamento indisponível');
    }
    saved = preferences;
  }
}

final devicePreferencesStoreProvider = Provider<DevicePreferencesStore>((ref) => SharedDevicePreferencesStore());

/// Valor lido antes do primeiro quadro (bootstrap), para o app não abrir no tema errado e depois trocar.
final initialDevicePreferencesProvider = Provider<DevicePreferences>((ref) => const DevicePreferences());

final devicePreferencesProvider = NotifierProvider<DevicePreferencesNotifier, DevicePreferences>(
  DevicePreferencesNotifier.new,
);

class DevicePreferencesNotifier extends Notifier<DevicePreferences> {
  @override
  DevicePreferences build() => ref.watch(initialDevicePreferencesProvider);

  /// Aplica na hora; se gravar falhar, a escolha vale até fechar o app e o erro sobe para a tela avisar.
  Future<void> update(DevicePreferences next) async {
    state = next;
    await ref.read(devicePreferencesStoreProvider).save(next);
  }
}
