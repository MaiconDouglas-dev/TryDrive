import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart' show FlutterError, kReleaseMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show runApp;

import '../core/api/api_providers.dart';
import '../core/config/app_config.dart';
import '../core/logging/app_logger.dart';
import '../core/preferences/device_preferences.dart';
import '../core/session/logout_marker.dart';
import '../core/session/token_store.dart';
import 'app.dart';

/// Inicialização: valida a configuração, liga o tratamento central de erros e sobe o app com as dependências.
/// Lê só as preferências do aparelho antes do primeiro quadro (alguns ms, sob a splash nativa): o tema certo desde já.
Future<void> bootstrap(AppConfig config) async {
  const logger = AppLogger(enabled: !kReleaseMode);
  FlutterError.onError = (details) {
    // Só o tipo do erro: a mensagem pode conter dados exibidos na tela.
    logger.error('Erro de interface', details.exception);
    if (!kReleaseMode) {
      FlutterError.dumpErrorToConsole(details);
    }
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    logger.error('Erro não tratado', error);
    return true;
  };
  final store = SharedDevicePreferencesStore();
  // A leitura mais lenta da abertura começa já, junto com as preferências. Se falhar, o app lê de novo e trata o erro.
  final tokens = SecureTokenStore(null, PreferencesLogoutMarker())..read().ignore();
  var preferences = const DevicePreferences();
  try {
    preferences = await store.load();
  } on Object catch (e) {
    logger.error('Preferências do aparelho ilegíveis; usando o padrão', e);
  }
  runApp(
    ProviderScope(
      overrides: [
        appConfigProvider.overrideWithValue(config),
        tokenStoreProvider.overrideWithValue(tokens),
        devicePreferencesStoreProvider.overrideWithValue(store),
        initialDevicePreferencesProvider.overrideWithValue(preferences),
      ],
      child: const DeliveryApp(),
    ),
  );
}
