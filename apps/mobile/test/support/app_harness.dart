import 'dart:convert';

import 'package:delivery_intelligence/app/app.dart';
import 'package:delivery_intelligence/features/address_entry/data/commit_attempt_store.dart';
import 'package:delivery_intelligence/features/customer_contact/data/customer_phone_store.dart';
import 'package:dio/dio.dart';
import 'package:delivery_intelligence/core/api/api_providers.dart';
import 'package:delivery_intelligence/core/config/app_config.dart';
import 'package:delivery_intelligence/core/preferences/device_preferences.dart';
import 'package:delivery_intelligence/core/session/token_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_adapter.dart';

/// Token de acesso falso de uma conta, no formato do servidor (JWT com a conta em `sub`), sem assinatura válida.
String testAccessToken(String account) {
  String part(Object value) => base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.${part({'sub': account})}.teste';
}

final testTokens = SessionTokens(accessToken: testAccessToken('conta-t'), refreshToken: 'refresh-t');

final devConfig = AppConfig(environment: AppEnvironment.dev, apiBaseUrl: Uri.parse('http://10.0.2.2:8080'));
final prodConfig = AppConfig(environment: AppEnvironment.prod, apiBaseUrl: Uri.parse('https://api.invalid'));

/// Armazenamento que falha na leitura (Keychain/Keystore indisponível).
class FailingTokenStore extends InMemoryTokenStore {
  int reads = 0;
  bool fail = true;

  @override
  Future<SessionTokens?> load() async {
    reads++;
    if (fail) {
      throw StateError('keystore indisponível');
    }
    return null;
  }
}

/// Usa o brilho simulado do aparelho nos testes que cobrem os dois temas.
Override get followSystemTheme =>
    initialDevicePreferencesProvider.overrideWithValue(const DevicePreferences(theme: ThemeMode.system));

/// Sobe o app inteiro (router, temas, sessão) com armazenamento em memória e servidor falso.
Future<FakeAdapter> pumpApp(
  WidgetTester tester, {
  TokenStore? store,
  bool signedIn = false,
  AppConfig? config,
  DevicePreferencesStore? preferences,
  CommitAttemptStore? attempts,
  CustomerPhoneStore? phones,
  List<Override> overrides = const [],
  Size size = const Size(390, 844),
  double textScale = 1,
  Brightness brightness = Brightness.light,
  Future<ResponseBody> Function(RequestOptions request)? server,
}) async {
  final adapter = FakeAdapter(server ?? (_) async => empty(204));
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appConfigProvider.overrideWithValue(config ?? devConfig),
        tokenStoreProvider.overrideWithValue(store ?? InMemoryTokenStore(signedIn ? testTokens : null)),
        devicePreferencesStoreProvider.overrideWithValue(preferences ?? InMemoryDevicePreferencesStore()),
        commitAttemptStoreProvider.overrideWithValue(attempts ?? InMemoryCommitAttemptStore()),
        customerPhoneStoreProvider.overrideWithValue(phones ?? InMemoryCustomerPhoneStore()),
        dioProvider.overrideWithValue(fakeDio(adapter)),
        ...overrides,
      ],
      child: const DeliveryApp(),
    ),
  );
  await tester.pumpAndSettle();
  return adapter;
}
