import 'package:delivery_intelligence/app/router.dart';
import 'package:delivery_intelligence/app/routes.dart';
import 'package:delivery_intelligence/core/session/app_session.dart';
import 'package:delivery_intelligence/core/session/token_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../support/app_harness.dart';

void main() {
  group('redirectFor', () {
    const locations = [
      AppRoutes.start,
      AppRoutes.welcome,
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
      expect(redirectFor(SessionStatus.unauthenticated, AppRoutes.home, devTools: true), AppRoutes.welcome);
      expect(redirectFor(SessionStatus.expired, AppRoutes.home, devTools: true), AppRoutes.welcome);
      expect(redirectFor(SessionStatus.unauthenticated, AppRoutes.devComponents, devTools: true), isNull);
      expect(redirectFor(SessionStatus.unauthenticated, AppRoutes.devComponents, devTools: false), AppRoutes.welcome);
      expect(redirectFor(SessionStatus.authenticated, AppRoutes.welcome, devTools: false), AppRoutes.home);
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
    expect(location(tester), AppRoutes.welcome);
    expect(adapter.requests, isEmpty);
  });

  testWidgets('com sessão guardada: abre no início, sem chamada de rede', (tester) async {
    final adapter = await pumpApp(tester, store: InMemoryTokenStore(testTokens));
    expect(location(tester), AppRoutes.home);
    expect(find.text('Sessão ativa'), findsOneWidget);
    expect(adapter.requests, isEmpty);
  });

  testWidgets('logout confirma, apaga a sessão, revoga no servidor e limpa o histórico', (tester) async {
    final store = InMemoryTokenStore(testTokens);
    final adapter = await pumpApp(tester, store: store);
    await tester.tap(find.text('Ferramentas de desenvolvimento'));
    await tester.pumpAndSettle();
    expect(location(tester), AppRoutes.devTools);
    expect(await tester.binding.handlePopRoute(), isTrue); // botão voltar do Android desempilha
    await tester.pumpAndSettle();
    expect(location(tester), AppRoutes.home);

    await tester.tap(find.text('Sair da conta'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Sair da conta'));
    await tester.pumpAndSettle();

    expect(await store.read(), isNull);
    expect(location(tester), AppRoutes.welcome);
    expect(container(tester).read(routerProvider).canPop(), isFalse); // não volta para a área logada
    expect(adapter.requests.single.path, '/api/v1/auth/logout');
    expect(adapter.sentAuthorization.single, isNull); // logout é público: só o refresh no corpo
  });

  testWidgets('cancelar o logout mantém a sessão', (tester) async {
    final store = InMemoryTokenStore(testTokens);
    await pumpApp(tester, store: store);
    await tester.tap(find.text('Sair da conta'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(await store.read(), isNotNull);
    expect(location(tester), AppRoutes.home);
  });

  testWidgets('sessão expirada volta para a entrada com aviso', (tester) async {
    await pumpApp(tester, store: InMemoryTokenStore(testTokens));
    container(tester).read(appSessionProvider.notifier).expired();
    await tester.pumpAndSettle();
    expect(location(tester), AppRoutes.welcome);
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
    expect(location(tester), AppRoutes.welcome);
    expect(store.reads, 2);
  });

  testWidgets('produção: ferramentas de desenvolvimento não existem', (tester) async {
    await pumpApp(tester, config: prodConfig);
    expect(find.text('Ferramentas de desenvolvimento'), findsNothing);
    container(tester).read(routerProvider).go(AppRoutes.devComponents);
    await tester.pumpAndSettle();
    expect(location(tester), AppRoutes.welcome);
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
