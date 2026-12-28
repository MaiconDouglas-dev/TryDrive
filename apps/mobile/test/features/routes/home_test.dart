import 'package:delivery_intelligence/app/routes.dart';
import 'package:delivery_intelligence/core/session/token_store.dart';
import 'package:delivery_intelligence/features/routes/application/home_providers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delivery_intelligence/app/router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/app_harness.dart';
import '../../support/fake_adapter.dart';
import '../../support/fake_delivery_backend.dart';

String location(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(Scaffold).first)).read(routerProvider).state.matchedLocation;

void main() {
  late FakeDeliveryBackend backend;
  var now = DateTime(2026, 12, 17, 10);

  setUp(() {
    backend = FakeDeliveryBackend();
    now = DateTime(2026, 12, 17, 10);
  });

  Future<FakeAdapter> pumpHome(WidgetTester tester, {Size size = const Size(390, 844), double textScale = 1}) =>
      pumpApp(
        tester,
        store: InMemoryTokenStore(testTokens),
        size: size,
        textScale: textScale,
        overrides: [clockProvider.overrideWithValue(() => now)],
        server: backend.handle,
      );

  void addRoute(
    String id,
    String name, {
    int stops = 0,
    int parcels = 0,
    int delivered = 0,
    String status = 'PLANNING',
  }) => backend.routes.add({
    'id': id,
    'serviceDate': '2026-12-17',
    'name': name,
    'createdAt': '2026-12-17T08:00:00Z',
    'stops': stops,
    'parcels': parcels,
    'delivered': delivered,
    'status': status,
  });

  testWidgets('sem rotas: "Monte sua rota" com os dois atalhos e nenhuma rota criada ao abrir', (tester) async {
    final server = await pumpHome(tester);
    expect(find.text('Monte sua rota'), findsOneWidget);
    expect(find.text('Digitar endereço'), findsOneWidget);
    expect(find.text('Colar lista'), findsOneWidget);
    expect(find.byTooltip('Abrir Ajustes'), findsOneWidget);
    final routeCalls = server.requests.where((r) => r.path == '/api/v1/routes');
    expect(routeCalls.map((r) => r.method).toSet(), {'GET'});
    expect(routeCalls.first.queryParameters, {'from': '2026-12-17', 'to': '2026-12-17'});
  });

  testWidgets('rota do dia com progresso e estado reais', (tester) async {
    addRoute('r1', 'Rota 17/12/2026', stops: 3, parcels: 5, delivered: 2, status: 'IN_PROGRESS');
    await pumpHome(tester);
    expect(find.text('Rota 17/12/2026'), findsOneWidget);
    expect(find.text('Em andamento · 3 paradas · 5 encomendas · 2 entregues'), findsOneWidget);
    expect(find.text('Adicionar parada'), findsOneWidget);
    expect(find.text('Monte sua rota'), findsNothing);
  });

  testWidgets('erro ao carregar oferece tentar de novo', (tester) async {
    var fail = true;
    backend.override = (r) async => fail && r.path == '/api/v1/routes' ? problem(500, 'INTERNAL') : null;
    await pumpHome(tester);
    expect(find.text('Não foi possível carregar suas rotas.'), findsOneWidget);
    fail = false;
    await tester.tap(find.text('Tentar de novo'));
    await tester.pumpAndSettle();
    expect(find.text('Monte sua rota'), findsOneWidget);
  });

  testWidgets('várias rotas: escolhe o destino e o menu abre as duas entradas', (tester) async {
    addRoute('r1', 'Manhã');
    addRoute('r2', 'Tarde');
    await pumpHome(tester);
    expect(find.text('ESCOLHA A ROTA QUE RECEBE AS NOVAS PARADAS'), findsOneWidget);
    await tester.tap(find.text('Tarde'));
    await tester.pumpAndSettle();
    expect(tester.getSemantics(find.text('Tarde')).flagsCollection.isSelected.toBoolOrNull(), isTrue);
    expect(tester.getSemantics(find.text('Manhã')).flagsCollection.isSelected.toBoolOrNull(), isFalse);

    await tester.tap(find.text('Adicionar parada'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(MenuItemButton, 'Digitar endereço'), findsOneWidget);
    expect(find.widgetWithText(MenuItemButton, 'Colar lista'), findsOneWidget);
    await tester.tap(find.widgetWithText(MenuItemButton, 'Colar lista'));
    await tester.pumpAndSettle();
    expect(location(tester), AppRoutes.entryPaste);
  });

  testWidgets('menu fechado devolve o foco ao botão', (tester) async {
    addRoute('r1', 'Rota 17/12/2026');
    await pumpHome(tester);
    await tester.tap(find.text('Adicionar parada'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(MenuItemButton), findsNothing);
    final button = tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Adicionar parada'));
    expect(button.focusNode?.hasFocus, isTrue);
  });

  testWidgets('virada do dia ao voltar do segundo plano consulta o dia novo', (tester) async {
    final server = await pumpHome(tester);
    now = DateTime(2026, 12, 18, 0, 5);
    backend.today = '2026-12-18';
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(server.requests.last.queryParameters, {'from': '2026-12-18', 'to': '2026-12-18'});
    expect(find.text('Monte sua rota'), findsOneWidget);
  });

  testWidgets('troca de conta relê as rotas da conta nova', (tester) async {
    addRoute('r1', 'Rota da conta A');
    final store = InMemoryTokenStore(testTokens);
    await pumpApp(
      tester,
      store: store,
      overrides: [clockProvider.overrideWithValue(() => now)],
      server: backend.handle,
    );
    expect(find.text('Rota da conta A'), findsOneWidget);
    backend.routes.clear();
    await store.start(const SessionTokens(accessToken: 'b', refreshToken: 'rb'));
    await tester.pumpAndSettle();
    expect(find.text('Rota da conta A'), findsNothing);
    expect(find.text('Monte sua rota'), findsOneWidget);
  });

  for (final width in [320.0, 360.0, 375.0, 390.0, 412.0, 430.0]) {
    testWidgets('vazia sem overflow em $width pt com texto 2x', (tester) async {
      await pumpHome(tester, size: Size(width, 780), textScale: 2);
      expect(tester.takeException(), isNull);
    });

    testWidgets('várias rotas sem overflow em $width pt com texto 2x', (tester) async {
      addRoute('r1', 'Rota da manhã no centro', stops: 12, parcels: 40, delivered: 10, status: 'IN_PROGRESS');
      addRoute('r2', 'Tarde');
      await pumpHome(tester, size: Size(width, 780), textScale: 2);
      expect(find.text('Tarde'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
