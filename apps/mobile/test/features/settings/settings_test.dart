import 'dart:convert';
import 'dart:io';

import 'package:delivery_intelligence/features/address_entry/data/commit_attempt_store.dart';
import 'package:delivery_intelligence/app/app_version.dart';
import 'package:delivery_intelligence/app/router.dart';
import 'package:delivery_intelligence/app/routes.dart';
import 'package:delivery_intelligence/core/preferences/device_preferences.dart';
import 'package:delivery_intelligence/core/session/token_store.dart';
import 'package:delivery_intelligence/features/auth/data/federated_sign_in.dart';
import 'package:delivery_intelligence/features/settings/data/file_sharer.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:go_router/go_router.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/app_harness.dart';
import '../../support/fake_adapter.dart';
import '../../support/fake_federated.dart';

/// Servidor falso dos Ajustes, com dados sintéticos. [routes] sobrescreve respostas por "MÉTODO caminho".
class _Server {
  _Server([Map<String, Future<ResponseBody> Function(RequestOptions)> routes = const {}]) : _routes = routes;

  final Map<String, Future<ResponseBody> Function(RequestOptions)> _routes;
  bool hasPassword = true;
  List<Map<String, Object?>> linked = [];
  List<String> available = [];

  static final profile = {
    'displayName': 'Motorista Teste',
    'baseCity': 'Campinas',
    'platforms': ['SHOPEE'],
    'navApp': 'ASK',
    'locale': 'pt-BR',
    'theme': 'SYSTEM',
    'defaultServiceTimeS': 90,
    'version': 3,
  };

  Future<ResponseBody> handle(RequestOptions r) async {
    final key = '${r.method} ${r.path}';
    final override = _routes[key];
    if (override != null) {
      return override(r);
    }
    return switch (key) {
      'GET /api/v1/me/entitlements' => jsonBody(200, {
        'plan': {'name': 'Gratuito'},
      }),
      'GET /api/v1/me' => jsonBody(200, profile),
      'PUT /api/v1/me' => jsonBody(200, {...profile, ...jsonDecode(r.data as String) as Map<String, Object?>}),
      'GET /api/v1/account' => jsonBody(200, {
        'id': 'u1',
        'email': 'motorista@example.test',
        'createdAt': '2026-12-01T12:00:00Z',
        'emailVerified': false,
        'hasPassword': hasPassword,
      }),
      'GET /api/v1/account/sessions' => jsonBody(200, [
        {'id': 's-current', 'deviceLabel': 'android', 'platform': 'ANDROID', 'current': true},
        {
          'id': 's-other',
          'deviceLabel': 'ios',
          'platform': 'IOS',
          'current': false,
          'lastSeenAt': '2026-12-16T09:30:00Z',
        },
        {'id': 's-named', 'deviceLabel': 'Tablet da garagem', 'platform': 'OTHER', 'current': false},
      ]),
      'GET /api/v1/account/sign-in-methods' => jsonBody(200, {
        'password': hasPassword,
        'linked': linked,
        'available': available,
      }),
      _ => empty(204),
    };
  }
}

Future<FakeAdapter> _open(
  WidgetTester tester,
  String route,
  _Server server, {
  List<Override> overrides = const [],
  InMemoryTokenStore? store,
  DevicePreferencesStore? preferences,
  Size size = const Size(390, 844),
  double textScale = 1,
}) async {
  final adapter = await pumpApp(
    tester,
    store: store ?? InMemoryTokenStore(testTokens),
    preferences: preferences,
    server: server.handle,
    overrides: overrides,
    size: size,
    textScale: textScale,
  );
  _router(tester).go(route);
  await tester.pumpAndSettle();
  return adapter;
}

GoRouter _router(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(Scaffold).first)).read(routerProvider);

extension on GoRouter {
  String get location => routerDelegate.currentConfiguration.uri.toString();
}

Iterable<RequestOptions> _sent(FakeAdapter adapter, String method, String path) =>
    adapter.requests.where((r) => r.method == method && r.path == path);

Future<void> _reveal(WidgetTester tester, Finder finder) =>
    tester.scrollUntilVisible(finder, 200, scrollable: find.byType(Scrollable).last);

Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

class _FakeSharer implements FileSharer {
  final shared = <String, String>{};
  @override
  Future<void> shareJson(String fileName, String json, {Rect? origin}) async => shared[fileName] = json;
}

void main() {
  group('Ajustes', () {
    testWidgets('grupos da revisão, permissão da câmera informada e versão do app', (tester) async {
      await _open(tester, AppRoutes.settings, _Server());
      for (final text in [
        'Minha conta',
        'Métodos de acesso',
        'Segurança e sessões',
        'Aparência',
        'Aplicativo de navegação',
        'Sons e vibrações',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      await tester.scrollUntilVisible(find.text('Sair da conta'), 200, scrollable: find.byType(Scrollable).last);
      expect(find.text('Só a câmera'), findsOneWidget);
      expect(find.textContaining('A câmera serve só para ler etiquetas'), findsOneWidget);
      expect(find.text(appVersionLabel), findsOneWidget);
      expect(find.text('Ferramentas de desenvolvimento'), findsOneWidget); // dev: dentro de Ajustes
    });

    testWidgets('produção: sem ferramentas de desenvolvimento', (tester) async {
      await pumpApp(tester, store: InMemoryTokenStore(testTokens), config: prodConfig, server: _Server().handle);
      _router(tester).go(AppRoutes.settings);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Sair da conta'), 200, scrollable: find.byType(Scrollable).last);
      expect(find.text('Ferramentas de desenvolvimento'), findsNothing);
    });

    testWidgets('Privacidade explica o uso da câmera e não nega que ela é usada', (tester) async {
      await _open(tester, AppRoutes.settingsPrivacy, _Server());
      await _reveal(tester, find.textContaining('Câmera: usada só quando você lê uma etiqueta'));
      await _reveal(tester, find.text('O app ainda não usa sua localização.'));
      await tester.pumpAndSettle();
      expect(find.textContaining('nem a câmera'), findsNothing);
    });

    // Os textos acima dizem "só a câmera" e "não usa localização": permissão nova quebra aqui até o texto mudar.
    test('permissões declaradas batem com o que Ajustes e Privacidade dizem', () {
      final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      final android = RegExp(r'<uses-permission\b[^>]*>', dotAll: true)
          .allMatches(manifest)
          .map((m) => m.group(0)!)
          .where((tag) => !tag.contains('tools:node="remove"'))
          .map((tag) => RegExp(r'android\.permission\.(\w+)').firstMatch(tag)!.group(1))
          .toSet();
      expect(android.difference({'INTERNET'}), {'CAMERA'});
      final plist = File('ios/Runner/Info.plist').readAsStringSync();
      expect(RegExp(r'NS\w+UsageDescription').allMatches(plist).map((m) => m.group(0)), ['NSCameraUsageDescription']);
    });

    test('a versão exibida é a do pubspec', () {
      final pubspec = File('pubspec.yaml').readAsLinesSync().firstWhere((l) => l.startsWith('version:'));
      expect(pubspec.split(':').last.trim(), appVersion);
    });
  });

  group('preferências do aparelho', () {
    testWidgets('sem preferência, abre em modo claro mesmo com o aparelho no escuro', (tester) async {
      await pumpApp(tester, brightness: Brightness.dark);
      expect(tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode, ThemeMode.light);
      expect(Theme.of(tester.element(find.byType(Scaffold).first)).brightness, Brightness.light);
    });

    testWidgets('Igual ao sistema acompanha o aparelho e fica gravado', (tester) async {
      final preferences = InMemoryDevicePreferencesStore();
      await _open(tester, AppRoutes.settingsAppearance, _Server(), preferences: preferences);
      await tester.tap(find.text('Igual ao sistema'));
      await tester.pumpAndSettle();
      expect(preferences.saved.theme, ThemeMode.system);
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await tester.pumpAndSettle();
      expect(Theme.of(tester.element(find.byType(Scaffold).last)).brightness, Brightness.dark);
    });

    testWidgets('tema escuro vale na hora e fica gravado no aparelho', (tester) async {
      final preferences = InMemoryDevicePreferencesStore();
      await _open(tester, AppRoutes.settingsAppearance, _Server(), preferences: preferences);
      await tester.tap(find.text('Escuro'));
      await tester.pumpAndSettle();
      expect(preferences.saved.theme, ThemeMode.dark);
      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(app.themeMode, ThemeMode.dark);
    });

    testWidgets('falha ao gravar: aplica e avisa que vale até fechar o app', (tester) async {
      final preferences = InMemoryDevicePreferencesStore()..failWrites = true;
      await _open(tester, AppRoutes.settingsAppearance, _Server(), preferences: preferences);
      await tester.tap(find.text('Escuro'));
      await tester.pumpAndSettle();
      expect(tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode, ThemeMode.dark);
      expect(find.textContaining('A escolha vale até você fechar o app'), findsOneWidget);
    });

    testWidgets('vibração desligada fica gravada', (tester) async {
      final preferences = InMemoryDevicePreferencesStore();
      await _open(tester, AppRoutes.settingsSounds, _Server(), preferences: preferences);
      await tester.tap(find.text('Vibração ao tocar'));
      await tester.pumpAndSettle();
      expect(preferences.saved.haptics, isFalse);
      expect(find.textContaining('ainda não emite sons'), findsOneWidget);
    });
  });

  group('aplicativo de navegação (conta)', () {
    testWidgets('Android: sem Apple Maps; a escolha vai para /me com o perfil inteiro e a versão', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final adapter = await _open(tester, AppRoutes.settingsNavigationApp, _Server());
      expect(find.text('Apple Maps'), findsNothing);
      await tester.tap(find.text('Waze'));
      await tester.pumpAndSettle();
      final put = _sent(adapter, 'PUT', '/api/v1/me').single;
      final body = jsonDecode(put.data as String) as Map<String, Object?>;
      expect(body['navApp'], 'WAZE');
      expect(body['version'], 3);
      expect(body['displayName'], 'Motorista Teste'); // substituição completa não apaga os outros campos
      expect(body['baseCity'], 'Campinas');
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('iOS: Apple Maps aparece', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await _open(tester, AppRoutes.settingsNavigationApp, _Server());
      expect(find.text('Apple Maps'), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });
  });

  group('conta', () {
    testWidgets('mostra e-mail, nome e plano, sem CPF nem telefone', (tester) async {
      await _open(tester, AppRoutes.settingsAccount, _Server());
      expect(find.text('motorista@example.test'), findsOneWidget);
      expect(find.text('Motorista Teste'), findsOneWidget);
      expect(find.text('Gratuito'), findsOneWidget);
      expect(find.text('Alterar senha'), findsOneWidget);
      expect(find.textContaining('CPF'), findsNothing);
    });

    testWidgets('conta só com Google: sem opção de alterar senha', (tester) async {
      await _open(tester, AppRoutes.settingsAccount, _Server()..hasPassword = false);
      expect(find.text('Alterar senha'), findsNothing);
    });

    testWidgets('senha atual errada aparece no campo certo', (tester) async {
      await _open(
        tester,
        AppRoutes.settingsChangePassword,
        _Server({'POST /api/v1/account/password': (_) async => problem(401, 'INVALID_CREDENTIALS')}),
      );
      await tester.enterText(find.byType(TextField).at(0), 'errada-2026');
      await tester.enterText(find.byType(TextField).at(1), 'nova-rota-segura-2027');
      await tester.tap(find.widgetWithText(FilledButton, 'Alterar senha'));
      await tester.pumpAndSettle();
      expect(find.text('A senha atual não confere.'), findsOneWidget);
    });
  });

  group('segurança e sessões', () {
    testWidgets('encerra outro aparelho pelo id, sem tocar na sessão atual', (tester) async {
      final adapter = await _open(tester, AppRoutes.settingsSecurity, _Server());
      expect(find.text('Este aparelho'), findsOneWidget);
      expect(find.text('iPhone'), findsOneWidget); // rótulo igual à plataforma: mostra a plataforma
      expect(find.text('Tablet da garagem'), findsOneWidget); // rótulo que diz mais vira o título
      expect(find.text('Encerrar sessão'), findsNWidgets(2)); // só nos outros aparelhos
      await tester.tap(find.text('Encerrar sessão').first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Encerrar sessão').last);
      await tester.pumpAndSettle();
      expect(_sent(adapter, 'DELETE', '/api/v1/account/sessions/s-other'), hasLength(1));
      expect(adapter.requests.where((r) => r.path.contains('s-current')), isEmpty);
    });

    testWidgets('encerrar todas: servidor revoga e o aparelho sai da conta', (tester) async {
      final store = InMemoryTokenStore(testTokens);
      final adapter = await _open(tester, AppRoutes.settingsSecurity, _Server(), store: store);
      await tester.tap(find.text('Encerrar todas as sessões'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Encerrar todas as sessões').last);
      await tester.pumpAndSettle();
      expect(_sent(adapter, 'POST', '/api/v1/auth/logout-all'), hasLength(1));
      expect(await store.read(), isNull);
      expect(_router(tester).location, AppRoutes.login);
    });

    testWidgets('sem rede: mensagem compreensível e lista mantida', (tester) async {
      await _open(
        tester,
        AppRoutes.settingsSecurity,
        _Server({
          'DELETE /api/v1/account/sessions/s-other': (r) async =>
              throw DioException(requestOptions: r, type: DioExceptionType.connectionError),
        }),
      );
      await tester.tap(find.text('Encerrar sessão').first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Encerrar sessão').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('Sem conexão'), findsOneWidget);
      expect(find.text('Este aparelho'), findsOneWidget);
    });
  });

  group('métodos de acesso', () {
    testWidgets('sem credenciais externas configuradas: só a senha, sem botão morto', (tester) async {
      await _open(
        tester,
        AppRoutes.settingsSignInMethods,
        _Server(),
        overrides: [federatedSignInProvider.overrideWithValue(FakeFederated(available: false))],
      );
      expect(find.text('Senha'), findsOneWidget);
      expect(find.text('Configurada'), findsOneWidget);
      expect(find.textContaining('Vincular'), findsNothing);
      expect(find.textContaining('quando estiver disponível'), findsOneWidget); // explica, sem prometer prazo
      await tester.pumpAndSettle();
    });

    testWidgets('vincular Google envia o token novo do provedor', (tester) async {
      final adapter = await _open(
        tester,
        AppRoutes.settingsSignInMethods,
        _Server()..available = ['GOOGLE'],
        overrides: [federatedSignInProvider.overrideWithValue(FakeFederated(googleToken: 'google-id-token'))],
      );
      await tester.tap(find.text('Vincular Google'));
      await tester.pumpAndSettle();
      final link = _sent(adapter, 'POST', '/api/v1/account/sign-in-methods/google').single;
      expect(jsonDecode(link.data as String), {'idToken': 'google-id-token'});
      expect(find.text('Google vinculado.'), findsOneWidget);
    });

    testWidgets('último método de acesso não sai: mensagem clara', (tester) async {
      await _open(
        tester,
        AppRoutes.settingsSignInMethods,
        _Server({
            'POST /api/v1/account/sign-in-methods/google/unlink': (_) async => problem(409, 'LAST_SIGN_IN_METHOD'),
          })
          ..hasPassword = false
          ..available = ['GOOGLE']
          ..linked = [
            {'provider': 'GOOGLE', 'linkedAt': '2026-12-01T12:00:00Z'},
          ],
        overrides: [federatedSignInProvider.overrideWithValue(FakeFederated(googleToken: 't'))],
      );
      await tester.tap(find.widgetWithText(TextButton, 'Desvincular Google'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Desvincular Google').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('único método de acesso'), findsOneWidget);
    });
  });

  group('exportação', () {
    testWidgets('identidade antiga: pede a senha, confirma e repete; o arquivo vai para o compartilhamento', (
      tester,
    ) async {
      var exports = 0;
      final sharer = _FakeSharer();
      final adapter = await _open(
        tester,
        AppRoutes.settingsExport,
        _Server({
          'POST /api/v1/account/export': (_) async =>
              ++exports == 1 ? problem(403, 'REAUTHENTICATION_REQUIRED') : jsonBody(200, {'format': 'trydrive-export'}),
        }),
        overrides: [fileSharerProvider.overrideWithValue(sharer)],
      );
      await tester.tap(find.text('Gerar arquivo'));
      await _frames(tester); // o botão gira enquanto o painel está aberto: pumpAndSettle não assentaria
      expect(find.text('Confirme que é você'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, 'rota-segura-2026');
      await tester.tap(find.widgetWithText(FilledButton, 'Confirmar'));
      await _frames(tester);
      await tester.pumpAndSettle();
      final reauth = _sent(adapter, 'POST', '/api/v1/account/reauthenticate').single;
      expect(jsonDecode(reauth.data as String), {'password': 'rota-segura-2026'});
      expect(exports, 2);
      expect(jsonDecode(sharer.shared['trydrive-meus-dados.json']!), {'format': 'trydrive-export'});
    });

    testWidgets('desistir da confirmação não exporta', (tester) async {
      final sharer = _FakeSharer();
      await _open(
        tester,
        AppRoutes.settingsExport,
        _Server({'POST /api/v1/account/export': (_) async => problem(403, 'REAUTHENTICATION_REQUIRED')}),
        overrides: [fileSharerProvider.overrideWithValue(sharer)],
      );
      await tester.tap(find.text('Gerar arquivo'));
      await _frames(tester);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(sharer.shared, isEmpty);
    });
  });

  group('exclusão de conta', () {
    testWidgets('sem digitar EXCLUIR nada é enviado', (tester) async {
      final adapter = await _open(tester, AppRoutes.settingsDeleteAccount, _Server());
      await _reveal(tester, find.byType(TextField));
      await tester.enterText(find.byType(TextField), 'excluir');
      await _reveal(tester, find.widgetWithText(OutlinedButton, 'Excluir minha conta'));
      await tester.tap(find.widgetWithText(OutlinedButton, 'Excluir minha conta'));
      await tester.pumpAndSettle();
      expect(find.text('Digite EXCLUIR, em letras maiúsculas.'), findsOneWidget);
      expect(_sent(adapter, 'POST', '/api/v1/account/deletion'), isEmpty);
      await tester.enterText(find.byType(TextField), 'EXCLUIR');
      await tester.pump();
      expect(find.text('Digite EXCLUIR, em letras maiúsculas.'), findsNothing); // corrigiu: o aviso some
    });

    for (final (status, message) in [
      ('COMPLETED', 'Sua conta foi excluída e os dados foram apagados.'),
      ('PENDING', 'Pedido de exclusão registrado.'),
    ]) {
      testWidgets('resultado $status: limpa o aparelho e diz o que de fato aconteceu', (tester) async {
        final store = InMemoryTokenStore(testTokens);
        final adapter = await _open(
          tester,
          AppRoutes.settingsDeleteAccount,
          _Server({
            'POST /api/v1/account/deletion': (_) async =>
                jsonBody(202, {'status': status, 'appleRevocation': 'NOT_APPLICABLE'}),
          }),
          store: store,
        );
        final attempts = ProviderScope.containerOf(
          tester.element(find.byType(Scaffold).first),
        ).read(commitAttemptStoreProvider) as InMemoryCommitAttemptStore;
        attempts.records.addAll({'conta-t': 'pendente', 'conta-b': 'de outra conta'});
        await _reveal(tester, find.byType(TextField));
        await tester.enterText(find.byType(TextField), 'EXCLUIR');
        await _reveal(tester, find.widgetWithText(OutlinedButton, 'Excluir minha conta'));
        await tester.tap(find.widgetWithText(OutlinedButton, 'Excluir minha conta'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(TextButton, 'Excluir minha conta').last);
        await tester.pumpAndSettle();
        expect(attempts.records.keys, isNot(contains('conta-t')), reason: 'US-1220');
        final request = _sent(adapter, 'POST', '/api/v1/account/deletion').single;
        expect((jsonDecode(request.data as String) as Map)['confirmation'], 'EXCLUIR');
        expect(await store.read(), isNull);
        expect(_router(tester).location, AppRoutes.login);
        expect(find.textContaining(message), findsOneWidget);
        if (status == 'PENDING') {
          expect(find.textContaining('foram apagados'), findsNothing);
        }
      });
    }
  });

  group('responsividade', () {
    for (final width in [320.0, 360.0, 375.0, 390.0, 412.0, 430.0]) {
      testWidgets('Ajustes e Segurança sem overflow em $width pt com texto 2.0x', (tester) async {
        await _open(tester, AppRoutes.settings, _Server(), size: Size(width, 700), textScale: 2);
        expect(tester.takeException(), isNull);
        _router(tester).go(AppRoutes.settingsSecurity);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        _router(tester).go(AppRoutes.settingsDeleteAccount);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });
}
