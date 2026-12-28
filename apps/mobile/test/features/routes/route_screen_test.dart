import 'package:delivery_intelligence/app/routes.dart';
import 'package:delivery_intelligence/core/session/app_session.dart';
import 'package:delivery_intelligence/core/session/token_store.dart';
import 'package:delivery_intelligence/features/customer_contact/application/customer_contact.dart';
import 'package:delivery_intelligence/features/customer_contact/data/customer_phone_store.dart';
import 'package:delivery_intelligence/features/routes/application/home_providers.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/app_harness.dart';
import '../../support/fake_adapter.dart';
import '../../support/fake_delivery_backend.dart';

Map<String, Object?> stop(int seq, String street, {String status = 'PENDING', List<Object?>? parcels}) => {
  'id': 's$seq',
  'seq': seq,
  'status': status,
  'address': {'street': street, 'number': '10', 'district': 'Centro', 'city': 'Campinas', 'state': 'SP'},
  'parcels': parcels ?? [parcel('p$seq')],
};

Map<String, Object?> parcel(String id, {String status = 'PENDING', String? externalId, String? complement}) => {
  'id': id,
  'status': status,
  'externalId': externalId,
  'complement': complement,
  'version': 0,
};

void main() {
  late FakeDeliveryBackend backend;
  late InMemoryCustomerPhoneStore phones;
  late InMemoryTokenStore session;
  late List<Uri> opened;
  late bool hasWhatsApp;
  late DateTime now;

  // Dentro do teste, e não em `setUp`: as filas destes objetos precisam nascer no relógio simulado.
  void prepare() {
    backend = FakeDeliveryBackend();
    phones = InMemoryCustomerPhoneStore();
    session = InMemoryTokenStore(testTokens);
    opened = [];
    hasWhatsApp = true;
    now = DateTime(2026, 12, 28, 10);
  }

  void testRoute(String description, Future<void> Function(WidgetTester) body) => testWidgets(description, (tester) {
    prepare();
    return body(tester);
  });

  Map<String, Object?> addRoute(List<Map<String, Object?>> stops, {String? next}) {
    final route = <String, Object?>{
      'id': 'r1',
      'serviceDate': '2026-12-28',
      'name': 'Rota de teste',
      'createdAt': '2026-12-28T08:00:00Z',
      'stops': stops.length,
      'parcels': stops.length,
      'delivered': 1,
      'status': 'IN_PROGRESS',
      'nextStopId': next,
      'stopList': stops,
    };
    backend.routes.add(route);
    return route;
  }

  Future<FakeAdapter> pump(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    double textScale = 1,
    Brightness brightness = Brightness.light,
    Future<ResponseBody> Function(RequestOptions)? server,
  }) => pumpApp(
    tester,
    store: session,
    phones: phones,
    size: size,
    textScale: textScale,
    brightness: brightness,
    server: server ?? backend.handle,
    overrides: [
      if (brightness == Brightness.dark) followSystemTheme,
      clockProvider.overrideWithValue(() => now),
      externalLauncherProvider.overrideWithValue((uri) async {
        opened.add(uri);
        return hasWhatsApp;
      }),
    ],
  );

  Future<void> openRoute(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Abrir rota'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Abrir rota'));
    await tester.pumpAndSettle();
  }

  Future<void> notify(WidgetTester tester, {String? phone}) async {
    await tester.ensureVisible(find.text('Avisar no WhatsApp').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Avisar no WhatsApp').first);
    await tester.pumpAndSettle();
    if (phone != null) {
      await tester.enterText(find.byType(TextField).first, phone);
    }
  }

  Future<void> tapOpen(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Abrir WhatsApp'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Abrir WhatsApp'));
    await tester.pumpAndSettle();
  }

  testRoute('próxima parada do servidor em destaque; as outras na ordem, e as concluídas no fim', (tester) async {
    addRoute([
      stop(
        0,
        'Rua Feita',
        status: 'COMPLETED',
        parcels: [parcel('p0', status: 'DELIVERED')],
      ),
      stop(1, 'Rua Um'),
      stop(2, 'Rua Dois'),
      stop(3, 'Rua Tres'),
    ], next: 's2');
    await pump(tester);
    expect(find.text('1 de 4 entregues'), findsOneWidget);
    expect(find.text('Rua Dois, 10'), findsOneWidget); // a Home já mostra a próxima parada
    await openRoute(tester);
    double y(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(y('Próxima parada'), lessThan(y('Rua Dois, 10')));
    expect(y('Rua Dois, 10'), lessThan(y('Rua Um, 10')));
    expect(y('Rua Um, 10'), lessThan(y('Rua Tres, 10')));
    expect(find.text('Na ordem em que foram adicionadas, ainda sem otimização.'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Rua Feita, 10'), 200, scrollable: find.byType(Scrollable).last);
    expect(y('Concluídas'), lessThan(y('Rua Feita, 10')));
    expect(find.byTooltip('Avisar no WhatsApp: Rua Feita, 10'), findsNothing); // já entregue
  });

  testRoute('abre a conversa com a mensagem pronta, sem endereço, e nada vai ao servidor', (tester) async {
    addRoute([stop(0, 'Rua Um')]);
    final server = await pump(tester);
    await openRoute(tester);
    final before = server.requests.length;
    await notify(tester, phone: '(19) 98765-4321');
    await tapOpen(tester);
    expect(opened.single.queryParameters['phone'], '5519987654321');
    expect(opened.single.queryParameters['text'], allOf(contains('entregador'), isNot(contains('Rua Um'))));
    expect(find.text('Abrir WhatsApp'), findsNothing); // painel fechado
    expect(server.requests.length, before);

    await notify(tester);
    expect(find.text('(19) 98765-4321'), findsOneWidget); // lembrado no mesmo dia
  });

  testRoute('número inválido não abre nada nem é guardado', (tester) async {
    addRoute([stop(0, 'Rua Um')]);
    await pump(tester);
    await openRoute(tester);
    await notify(tester, phone: '912345678');
    await tapOpen(tester);
    expect(find.text('Digite o DDD e o número.'), findsOneWidget);
    expect(opened, isEmpty);
    expect(phones.record, isNull);
  });

  testRoute('sem WhatsApp instalado, explica e mantém o que foi digitado', (tester) async {
    hasWhatsApp = false;
    addRoute([stop(0, 'Rua Um')]);
    await pump(tester);
    await openRoute(tester);
    await notify(tester, phone: '19987654321');
    await tapOpen(tester);
    expect(find.textContaining('Não foi possível abrir o WhatsApp'), findsOneWidget);
    expect(find.text('19987654321'), findsOneWidget);
  });

  testRoute('se o aparelho não guardar, a conversa abre assim mesmo', (tester) async {
    phones.failWrites = true;
    addRoute([stop(0, 'Rua Um')]);
    await pump(tester);
    await openRoute(tester);
    await notify(tester, phone: '19987654321');
    await tapOpen(tester);
    expect(opened, hasLength(1));
  });

  testRoute('várias encomendas na parada: escolhe o cliente e não mistura os números', (tester) async {
    addRoute([
      stop(
        0,
        'Rua Um',
        parcels: [
          parcel('pa', externalId: 'PED-1', complement: 'Apto 1'),
          parcel('pb', externalId: 'PED-2', complement: 'Apto 2'),
          parcel('pc', externalId: 'PED-3', status: 'DELIVERED'),
        ],
      ),
    ]);
    await pump(tester);
    await openRoute(tester);
    await notify(tester);
    expect(find.text('Abrir WhatsApp'), findsNothing);
    expect(find.text('PED-3'), findsNothing);
    await tester.tap(find.text('PED-1'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '19987654321');
    await tapOpen(tester);

    await notify(tester);
    await tester.tap(find.text('PED-2'));
    await tester.pumpAndSettle();
    expect(find.text('(19) 98765-4321'), findsNothing);
    await tester.tap(find.text('PED-1'));
    await tester.pumpAndSettle();
    expect(find.text('(19) 98765-4321'), findsOneWidget);
  });

  testRoute('sair da conta apaga os números', (tester) async {
    await phones.save('conta-t', now, 'p0', '19987654321');
    addRoute([stop(0, 'Rua Um')]);
    await pump(tester);
    expect(phones.record, isNotNull);
    ProviderScope.containerOf(tester.element(find.byType(Scaffold).first))
        .read(appSessionProvider.notifier)
        .logout()
        .ignore();
    await tester.pumpAndSettle();
    expect(phones.record, isNull);
  });

  testRoute('números de ontem são apagados ao abrir o app', (tester) async {
    await phones.save('conta-t', DateTime(2026, 12, 27), 'p0', '19987654321');
    await pump(tester);
    expect(phones.record, isNull);
  });

  testRoute('falha ao carregar oferece tentar de novo', (tester) async {
    addRoute([stop(0, 'Rua Um')]);
    var fail = true;
    await pump(
      tester,
      server: (r) async => fail && r.path == '/api/v1/routes/r1' ? problem(500, 'INTERNAL') : backend.handle(r),
    );
    await openRoute(tester);
    expect(find.text('Não foi possível carregar a rota.'), findsOneWidget);
    fail = false;
    await tester.tap(find.text('Tentar de novo'));
    await tester.pumpAndSettle();
    expect(find.text('Rua Um, 10'), findsOneWidget);
  });

  testRoute('a rota abre sem esperar: a Home já pediu os dados, uma vez só', (tester) async {
    addRoute([stop(0, 'Rua Um')]);
    final server = await pump(tester);
    int reads() => server.requests.where((r) => r.path == '/api/v1/routes/r1').length;
    expect(reads(), 1);
    await openRoute(tester);
    expect(find.text('Rua Um, 10'), findsOneWidget);
    expect(reads(), 1);
  });

  testRoute('falha ao atualizar mantém a rota na tela e avisa', (tester) async {
    addRoute([stop(0, 'Rua Um')]);
    var fail = false;
    await pump(
      tester,
      server: (r) async => fail && r.path == '/api/v1/routes/r1' ? problem(500, 'INTERNAL') : backend.handle(r),
    );
    await openRoute(tester);
    fail = true;
    await tester.fling(find.text('Rua Um, 10'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(find.text('Rua Um, 10'), findsOneWidget);
    expect(find.textContaining('Não foi possível atualizar'), findsOneWidget);
  });

  testRoute('rota grande só monta as linhas visíveis', (tester) async {
    addRoute([for (var i = 0; i < 150; i++) stop(i, 'Rua $i')]);
    await pump(tester);
    await openRoute(tester);
    expect(find.textContaining(', 10').evaluate().length, lessThan(30));
    expect(tester.takeException(), isNull);
  });

  for (final brightness in Brightness.values) {
    testRoute('rota e aviso atendem às diretrizes de acessibilidade (${brightness.name})', (tester) async {
      final semantics = tester.ensureSemantics();
      addRoute([stop(0, 'Rua Um'), stop(1, 'Rua Dois')]);
      await pump(tester, brightness: brightness);
      Future<void> check() async {
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      }

      await check();
      await openRoute(tester);
      await check();
      await notify(tester);
      await check();
      semantics.dispose();
    });
  }

  for (final width in [320.0, 430.0]) {
    testRoute('sem overflow em ${width.toInt()} pt com texto 2x', (tester) async {
      addRoute([stop(0, 'Avenida Doutor Francisco de Assis Pereira'), stop(1, 'Rua Dois')]);
      await pump(tester, size: Size(width, 700), textScale: 2);
      expect(tester.takeException(), isNull);
      GoRouter.of(tester.element(find.byType(Scaffold).last)).push(AppRoutes.route('r1')).ignore();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await notify(tester);
      expect(tester.takeException(), isNull);
    });
  }
}
