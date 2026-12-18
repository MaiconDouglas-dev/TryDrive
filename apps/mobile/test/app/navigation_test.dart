import 'package:delivery_intelligence/app/router.dart';
import 'package:delivery_intelligence/app/routes.dart';
import 'package:delivery_intelligence/core/session/app_session.dart';
import 'package:delivery_intelligence/core/session/token_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../support/app_harness.dart';

void main() {
  group('redirectFor', () {
    const locations = [
      AppRoutes.start,
      AppRoutes.login,
      AppRoutes.home,
      AppRoutes.devTools,
      AppRoutes.devComponents,
      '/qualquer',
    ];
    for (final devTools in [true, false]) {
      for (final status in SessionStatus.values) {
        test('sem laço: $status (devTools=$devTools)', () {
          for (final location in locations) {
            final target = redirectFor(status, location, devTools: devTools);
            if (target != null) {
              expect(redirectFor(status, target, devTools: devTools), isNull, reason: '$location → $target');
            }
          }
        });
      }
    }

    test('rotas protegidas exigem sessão; dev só com ferramentas ligadas', () {
      expect(redirectFor(SessionStatus.unauthenticated, AppRoutes.home, devTools: true), AppRoutes.login);
      expect(redirectFor(SessionStatus.expired, AppRoutes.home, devTools: true), AppRoutes.login);
      expect(redirectFor(SessionStatus.unauthenticated, AppRoutes.devComponents, devTools: true), isNull);
      expect(redirectFor(SessionStatus.unauthenticated, AppRoutes.devComponents, devTools: false), AppRoutes.login);
      expect(redirectFor(SessionStatus.authenticated, AppRoutes.login, devTools: false), AppRoutes.home);
      expect(redirectFor(SessionStatus.initializing, AppRoutes.home, devTools: false), AppRoutes.start);
    });
  });

  String location(WidgetTester tester) {
    final container = ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
    return container.read(routerProvider).state.matchedLocation;
  }

  ProviderContainer container(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));

  testWidgets('sem sessão guardada: abre na entrada, sem chamada de rede', (tester) async {
    final adapter = await pumpApp(tester);
    expect(location(tester), AppRoutes.login);
    expect(adapter.requests, isEmpty);
  });

  testWidgets('com sessão guardada: abre no início sem depender da rede', (tester) async {
    // Servidor fora do ar: a abertura só lê o armazenamento; o início aparece e só as rotas do dia ficam com erro.
    final adapter = await pumpApp(
      tester,
      store: InMemoryTokenStore(testTokens),
      server: (r) async => throw DioException.connectionError(requestOptions: r, reason: 'offline'),
    );
    expect(location(tester), AppRoutes.home);
    expect(find.text('Hoje'), findsOneWidget);
    expect(find.text('Não foi possível carregar suas rotas.'), findsOneWidget);
    expect(adapter.requests.map((r) => r.path).toSet(), {'/api/v1/routes'});
  });

  testWidgets('logout confirma, apaga a sessão, revoga no servidor e limpa o histórico', (tester) async {
    final store = InMemoryTokenStore(testTokens);
    final adapter = await pumpApp(tester, store: store);
    await tester.tap(find.byTooltip('Abrir Ajustes'));
    await tester.pumpAndSettle();
    expect(location(tester), AppRoutes.settings);
    expect(await tester.binding.handlePopRoute(), isTrue); // botão voltar do Android desempilha
    await tester.pumpAndSettle();
    expect(location(tester), AppRoutes.home);

    await openLogout(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Sair da conta'));
    await tester.pumpAndSettle();

    expect(await store.read(), isNull);
    expect(location(tester), AppRoutes.login);
    expect(container(tester).read(routerProvider).canPop(), isFalse); // não volta para a área logada
    final logout = adapter.requests.indexWhere((r) => r.path == '/api/v1/auth/logout');
    expect(adapter.requests.where((r) => r.path.startsWith('/api/v1/auth')), hasLength(1));
    expect(adapter.sentAuthorization[logout], isNull); // logout é público: só o refresh no corpo
  });

  testWidgets('cancelar o logout mantém a sessão', (tester) async {
    final store = InMemoryTokenStore(testTokens);
    await pumpApp(tester, store: store);
    await openLogout(tester);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(await store.read(), isNotNull);
    expect(location(tester), AppRoutes.settings);
  });

  testWidgets('sessão expirada volta para a entrada com aviso', (tester) async {
    await pumpApp(tester, store: InMemoryTokenStore(testTokens));
    container(tester).read(appSessionProvider.notifier).expired();
    await tester.pumpAndSettle();
    expect(location(tester), AppRoutes.login);
    expect(find.text('Sua sessão expirou. Entre novamente para continuar.'), findsOneWidget);
  });

  testWidgets('falha ao ler o armazenamento: tela de recuperação e nova tentativa', (tester) async {
    final store = FailingTokenStore();
    await pumpApp(tester, store: store);
    expect(location(tester), AppRoutes.start);
    expect(find.text('Não foi possível abrir sua sessão neste aparelho.'), findsOneWidget);
    store.fail = false;
    await tester.tap(find.text('Tentar de novo'));
    await tester.pumpAndSettle();
    expect(location(tester), AppRoutes.login);
    expect(store.reads, 2);
  });

  testWidgets('produção: ferramentas de desenvolvimento não existem', (tester) async {
    await pumpApp(tester, config: prodConfig);
    expect(find.text('Ferramentas de desenvolvimento'), findsNothing);
    container(tester).read(routerProvider).go(AppRoutes.devComponents);
    await tester.pumpAndSettle();
    expect(location(tester), AppRoutes.login);
  });

  testWidgets('rota desconhecida com sessão: página não encontrada com volta ao início', (tester) async {
    await pumpApp(tester, store: InMemoryTokenStore(testTokens));
    container(tester).read(routerProvider).go('/nao-existe');
    await tester.pumpAndSettle();
    expect(find.text('Página não encontrada'), findsOneWidget);
    await tester.tap(find.text('Voltar ao início'));
    await tester.pumpAndSettle();
    expect(location(tester), AppRoutes.home);
  });

  testWidgets('botão voltar do Android na raiz não navega para área protegida', (tester) async {
    await pumpApp(tester);
    final handled = await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(handled, isFalse); // sistema fecha o app; nada a desempilhar
    expect(GoRouter.of(tester.element(find.byType(Scaffold).first)).canPop(), isFalse);
  });
}

/// "Sair da conta" fica em Ajustes, no fim da lista (CTO REVIEW 010, M3).
Future<void> openLogout(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Abrir Ajustes'));
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(find.text('Sair da conta'), 200, scrollable: find.byType(Scrollable).last);
  await tester.tap(find.text('Sair da conta'));
  await tester.pumpAndSettle();
}
