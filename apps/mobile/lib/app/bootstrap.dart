import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart' show FlutterError, kReleaseMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show runApp;

import '../core/api/api_providers.dart';
import '../core/config/app_config.dart';
import '../core/logging/app_logger.dart';
import 'app.dart';

/// Inicialização: valida a configuração, liga o tratamento central de erros e sobe o app com as dependências.
void bootstrap(AppConfig config) {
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
  runApp(ProviderScope(overrides: [appConfigProvider.overrideWithValue(config)], child: const DeliveryApp()));
}
