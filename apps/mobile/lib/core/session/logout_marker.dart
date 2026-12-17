import 'package:shared_preferences/shared_preferences.dart';

import 'token_store.dart';

/// Marca de logout pendente nas preferências do app (fora do Keychain/Keystore). Só um booleano: sem token, sem dado
/// pessoal. Ver [LogoutCleanup].
class PreferencesLogoutMarker implements LogoutMarker {
  PreferencesLogoutMarker([SharedPreferencesAsync? prefs]) : _prefs = prefs ?? SharedPreferencesAsync();

  static const key = 'session.signed_out_pending';

  final SharedPreferencesAsync _prefs;

  @override
  Future<bool> isPending() async => await _prefs.getBool(key) ?? false;

  @override
  Future<void> setPending() => _prefs.setBool(key, true);

  @override
  Future<void> clearPending() => _prefs.remove(key);
}
