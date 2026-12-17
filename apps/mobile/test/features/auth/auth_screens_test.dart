import 'dart:convert';

import 'package:delivery_intelligence/app/routes.dart';
import 'package:delivery_intelligence/core/session/token_store.dart';
import 'package:delivery_intelligence/features/auth/data/federated_sign_in.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/app_harness.dart';
import '../../support/fake_adapter.dart';

const _tokens = {'tokenType': 'Bearer', 'accessToken': 'a-1', 'refreshToken': 'r-1', 'expiresIn': 900};

ResponseBody _ok() => jsonBody(200, _tokens);

Map<String, dynamic> _body(RequestOptions r) =>
    (r.data is String ? jsonDecode(r.data as String) : r.data) as Map<String, dynamic>;

String _location(WidgetTester tester) =>
    GoRouter.of(tester.element(find.byType(Scaffold).last)).routerDelegate.currentConfiguration.uri.path;

Future<void> _go(WidgetTester tester, String location) async {
  GoRouter.of(tester.element(find.byType(Scaffold).last)).go(location);
  await tester.pumpAndSettle();
}

List<RequestOptions> _auth(FakeAdapter server) =>
    server.requests.where((r) => r.path.startsWith('/api/v1/auth')).toList();

Finder _field(String label) => find.widgetWithText(TextField, label);

/// Provedor federado de teste: nenhum SDK real; devolve o ID token escolhido pelo teste (ou null = cancelou).
class _FakeFederated implements FederatedSignIn {
  _FakeFederated({this.googleToken, this.appleToken});

  final String? googleToken;
  final String? appleToken;
  String? appleNonce;

  @override
  bool isAvailable(FederatedProvider provider) => true;

  @override
  Future<String?> google() async => googleToken;

  @override
  Future<String?> apple(String rawNonce) async {
    appleNonce = rawNonce;
    return appleToken;
  }
}

void main() {
  group('entrar', () {
    testWidgets('valida no aparelho sem chamar o servidor', (tester) async {
      final server = await pumpApp(tester);
      await tester.enterText(_field('E-mail'), 'sem-arroba');
      await tester.tap(find.widgetWithText(FilledButton, 'Entrar'));
      await tester.pumpAndSettle();
      expect(find.text('Informe um e-mail válido.'), findsOneWidget);
      expect(find.text('Informe a senha.'), findsOneWidget);
      expect(server.requests, isEmpty);
    });

    testWidgets('credenciais certas salvam a sessão e abrem o início', (tester) async {
      final store = InMemoryTokenStore();
      final server = await pumpApp(tester, store: store, server: (_) async => _ok());
      await tester.enterText(_field('E-mail'), '  Pessoa@Example.com ');
      await tester.enterText(_field('Senha'), 'rota-segura-2026');
      await tester.tap(find.widgetWithText(FilledButton, 'Entrar'));
      await tester.pumpAndSettle();

      expect(_auth(server).single.path, '/api/v1/auth/login');
      expect(_body(_auth(server).single)['email'], 'pessoa@example.com');
      expect((await store.read())?.tokens.accessToken, 'a-1');
      expect(_location(tester), AppRoutes.home);
    });

    testWidgets('senha errada mostra mensagem sem detalhes do servidor', (tester) async {
      await pumpApp(tester, server: (_) async => problem(401, 'INVALID_CREDENTIALS'));
      await tester.enterText(_field('E-mail'), 'a@b.co');
      await tester.enterText(_field('Senha'), 'errada-123');
      await tester.tap(find.widgetWithText(FilledButton, 'Entrar'));
      await tester.pumpAndSettle();
      expect(find.text('E-mail ou senha incorretos.'), findsOneWidget);
      expect(_location(tester), AppRoutes.login);
    });

    testWidgets('sem conexão: mensagem compreensível', (tester) async {
      await pumpApp(
        tester,
        server: (r) async => throw DioException.connectionError(requestOptions: r, reason: 'offline'),
      );
      await tester.enterText(_field('E-mail'), 'a@b.co');
      await tester.enterText(_field('Senha'), 'qualquer-123');
      await tester.tap(find.widgetWithText(FilledButton, 'Entrar'));
      await tester.pumpAndSettle();
      expect(find.text('Sem conexão com o servidor. Verifique a internet e tente de novo.'), findsOneWidget);
    });

    testWidgets('toques repetidos enviam um pedido só', (tester) async {
      final server = await pumpApp(
        tester,
        server: (_) async {
          await Future<void>.delayed(const Duration(milliseconds: 300));
          return _ok();
        },
      );
      await tester.enterText(_field('E-mail'), 'a@b.co');
      await tester.enterText(_field('Senha'), 'rota-segura-2026');
      final button = find.widgetWithText(FilledButton, 'Entrar');
      await tester.tap(button);
      await tester.pump();
      await tester.tap(button, warnIfMissed: false);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(server.requests.where((r) => r.path.endsWith('/login')), hasLength(1));
    });

    testWidgets('Apple e Google ficam ocultos sem configuração', (tester) async {
      await pumpApp(tester);
      expect(find.text('Continuar com Google'), findsNothing);
      expect(find.text('Continuar com Apple'), findsNothing);
      expect(find.text('ou'), findsNothing);
    });

    testWidgets('Google: o ID token vai para o servidor validar', (tester) async {
      final store = InMemoryTokenStore();
      final server = await pumpApp(
        tester,
        store: store,
        overrides: [federatedSignInProvider.overrideWithValue(_FakeFederated(googleToken: 'google-id-token'))],
        server: (_) async => _ok(),
      );
      await tester.ensureVisible(find.text('Continuar com Google'));
      await tester.tap(find.text('Continuar com Google'));
      await tester.pumpAndSettle();
      expect(_auth(server).single.path, '/api/v1/auth/federated/google');
      expect(_body(_auth(server).single)['idToken'], 'google-id-token');
      expect((await store.read())?.tokens.refreshToken, 'r-1');
    });

    testWidgets('Google cancelado pelo usuário não chama o servidor', (tester) async {
      final server = await pumpApp(tester, overrides: [federatedSignInProvider.overrideWithValue(_FakeFederated())]);
      await tester.ensureVisible(find.text('Continuar com Google'));
      await tester.tap(find.text('Continuar com Google'));
      await tester.pumpAndSettle();
      expect(server.requests, isEmpty);
      expect(find.textContaining('Não foi possível entrar com Google'), findsNothing);
    });

    testWidgets('Apple: nonce do servidor vai ao provedor e volta junto do token', (tester) async {
      final fake = _FakeFederated(appleToken: 'apple-id-token');
      final server = await pumpApp(
        tester,
        overrides: [federatedSignInProvider.overrideWithValue(fake)],
        server: (r) async => r.path.endsWith('/nonce')
            ? jsonBody(201, {'nonce': 'nonce-do-servidor', 'expiresAt': '2026-12-17T12:00:00Z'})
            : _ok(),
      );
      await tester.ensureVisible(find.text('Continuar com Apple'));
      await tester.tap(find.text('Continuar com Apple'));
      await tester.pumpAndSettle();
      expect(fake.appleNonce, 'nonce-do-servidor');
      final login = _auth(server).last;
      expect(login.path, '/api/v1/auth/federated/apple');
      expect(_body(login), containsPair('nonce', 'nonce-do-servidor'));
      expect(_location(tester), AppRoutes.home);
    });

    testWidgets('e-mail social de conta existente não é vinculado: mensagem clara', (tester) async {
      await pumpApp(
        tester,
        overrides: [federatedSignInProvider.overrideWithValue(_FakeFederated(googleToken: 't'))],
        server: (_) async => problem(409, 'FEDERATED_ACCOUNT_EXISTS'),
      );
      await tester.ensureVisible(find.text('Continuar com Google'));
      await tester.tap(find.text('Continuar com Google'));
      await tester.pumpAndSettle();
      expect(find.text('Já existe uma conta com este e-mail. Entre com e-mail e senha.'), findsOneWidget);
    });
  });

  group('criar conta', () {
    Future<FakeAdapter> openRegister(
      WidgetTester tester, {
      required Future<ResponseBody> Function(RequestOptions) server,
    }) async {
      final adapter = await pumpApp(tester, server: server);
      await _go(tester, AppRoutes.register);
      return adapter;
    }

    testWidgets('senhas diferentes e senha curta são apontadas antes de enviar', (tester) async {
      final server = await openRegister(tester, server: (_) async => empty(201));
      await tester.enterText(_field('E-mail'), 'nova@example.com');
      await tester.enterText(_field('Senha'), 'curta');
      await tester.enterText(_field('Confirmar senha'), 'outra');
      await tester.tap(find.widgetWithText(FilledButton, 'Criar conta'));
      await tester.pumpAndSettle();
      expect(find.text('Use pelo menos 8 caracteres.'), findsOneWidget);
      expect(find.text('As senhas não são iguais.'), findsOneWidget);
      expect(server.requests, isEmpty);
    });

    testWidgets('cadastro entra sozinho com as mesmas credenciais', (tester) async {
      final server = await openRegister(
        tester,
        server: (r) async => r.path.endsWith('/register') ? jsonBody(201, {'id': 'u-1'}) : _ok(),
      );
      await tester.enterText(_field('E-mail'), 'nova@example.com');
      await tester.enterText(_field('Senha'), 'rota-segura-2026');
      await tester.enterText(_field('Confirmar senha'), 'rota-segura-2026');
      await tester.tap(find.widgetWithText(FilledButton, 'Criar conta'));
      await tester.pumpAndSettle();
      expect(_auth(server).map((r) => r.path), ['/api/v1/auth/register', '/api/v1/auth/login']);
      expect(_location(tester), AppRoutes.home);
    });

    testWidgets('e-mail indisponível: mensagem que não confirma se a conta existe', (tester) async {
      await openRegister(tester, server: (_) async => problem(409, 'EMAIL_UNAVAILABLE'));
      await tester.enterText(_field('E-mail'), 'ja@example.com');
      await tester.enterText(_field('Senha'), 'rota-segura-2026');
      await tester.enterText(_field('Confirmar senha'), 'rota-segura-2026');
      await tester.tap(find.widgetWithText(FilledButton, 'Criar conta'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Não foi possível criar a conta com este e-mail'), findsOneWidget);
    });

    testWidgets('senha comum recusada pelo servidor aparece no campo', (tester) async {
      await openRegister(tester, server: (_) async => problem(400, 'WEAK_PASSWORD', extra: {'reason': 'TOO_COMMON'}));
      await tester.enterText(_field('E-mail'), 'nova@example.com');
      await tester.enterText(_field('Senha'), 'password1');
      await tester.enterText(_field('Confirmar senha'), 'password1');
      await tester.tap(find.widgetWithText(FilledButton, 'Criar conta'));
      await tester.pumpAndSettle();
      expect(find.text('Essa senha é muito comum. Escolha outra.'), findsOneWidget);
    });
  });

  group('recuperar senha', () {
    testWidgets('pedido mostra a mesma confirmação para qualquer e-mail', (tester) async {
      final server = await pumpApp(tester, server: (_) async => empty(202));
      await _go(tester, AppRoutes.forgotPassword);
      await tester.enterText(_field('E-mail'), 'qualquer@example.com');
      await tester.tap(find.widgetWithText(FilledButton, 'Enviar link'));
      await tester.pumpAndSettle();
      expect(server.requests.single.path, '/api/v1/auth/password/forgot');
      expect(find.textContaining('Se houver uma conta com este e-mail'), findsOneWidget);
    });

    testWidgets('sem provedor de e-mail: diz que está indisponível, não finge envio', (tester) async {
      await pumpApp(tester, server: (_) async => problem(503, 'PASSWORD_RESET_UNAVAILABLE'));
      await _go(tester, AppRoutes.forgotPassword);
      await tester.enterText(_field('E-mail'), 'qualquer@example.com');
      await tester.tap(find.widgetWithText(FilledButton, 'Enviar link'));
      await tester.pumpAndSettle();
      expect(find.text('A recuperação de senha está indisponível no momento. Tente mais tarde.'), findsOneWidget);
      expect(find.textContaining('Se houver uma conta'), findsNothing);
    });

    const token = 'AbCdEfGhIjKlMnOpQrStUvWxYz0123456789_-abcde';

    testWidgets('código do link vem preenchido e a redefinição volta para entrar', (tester) async {
      final server = await pumpApp(tester, server: (_) async => empty(204));
      await _go(tester, '${AppRoutes.resetPassword}?token=$token');
      expect(find.text(token), findsOneWidget);
      await tester.enterText(_field('Nova senha'), 'nova-senha-2026');
      await tester.enterText(_field('Confirmar senha'), 'nova-senha-2026');
      await tester.tap(find.widgetWithText(FilledButton, 'Salvar nova senha'));
      await tester.pumpAndSettle();
      expect(_body(server.requests.single), {'token': token, 'newPassword': 'nova-senha-2026'});
      expect(_location(tester), AppRoutes.login);
      expect(find.text('Senha redefinida. Entre com a nova senha.'), findsOneWidget);
    });

    testWidgets('link vencido oferece pedir outro', (tester) async {
      await pumpApp(tester, server: (_) async => problem(400, 'RESET_TOKEN_EXPIRED'));
      await _go(tester, '${AppRoutes.resetPassword}?token=$token');
      await tester.enterText(_field('Nova senha'), 'nova-senha-2026');
      await tester.enterText(_field('Confirmar senha'), 'nova-senha-2026');
      await tester.tap(find.widgetWithText(FilledButton, 'Salvar nova senha'));
      await tester.pumpAndSettle();
      expect(find.text('Este link expirou. Peça um novo.'), findsOneWidget);
      await tester.tap(find.text('Pedir novo link'));
      await tester.pumpAndSettle();
      expect(_location(tester), AppRoutes.forgotPassword);
    });

    testWidgets('código colado incompleto é recusado no aparelho', (tester) async {
      final server = await pumpApp(tester);
      await _go(tester, AppRoutes.resetPassword);
      await tester.enterText(_field('Código do e-mail'), 'pedaco');
      await tester.enterText(_field('Nova senha'), 'nova-senha-2026');
      await tester.enterText(_field('Confirmar senha'), 'nova-senha-2026');
      await tester.tap(find.widgetWithText(FilledButton, 'Salvar nova senha'));
      await tester.pumpAndSettle();
      expect(find.text('Cole o código completo que chegou no e-mail.'), findsOneWidget);
      expect(server.requests, isEmpty);
    });
  });
}
