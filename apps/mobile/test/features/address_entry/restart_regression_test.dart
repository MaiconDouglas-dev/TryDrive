import 'dart:async';
import 'dart:convert';

import 'package:delivery_intelligence/core/api/api_providers.dart';
import 'package:delivery_intelligence/core/session/app_session.dart';
import 'package:delivery_intelligence/core/session/token_store.dart';
import 'package:delivery_intelligence/features/address_entry/application/address_entry_controller.dart';
import 'package:delivery_intelligence/features/address_entry/data/commit_attempt_store.dart';
import 'package:delivery_intelligence/features/routes/application/home_providers.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/app_harness.dart';
import '../../support/fake_adapter.dart';
import '../../support/fake_delivery_backend.dart';

/// US-1220: a confirmação sem resposta sobrevive ao fechamento do app. Dados sempre sintéticos.
void main() {
  const draft = 'Rua A, 1\nRua B, 2';
  const doubt = 'O app ainda não sabe se a última lista que você enviou entrou na rota';

  late FakeDeliveryBackend backend;
  late InMemoryCommitAttemptStore device;
  late DateTime now;

  setUp(() {
    now = DateTime(2026, 12, 17, 10);
    backend = FakeDeliveryBackend();
    backend.routes.add({
      'id': 'route-a',
      'serviceDate': '2026-12-17',
      'name': 'Rota A',
      'createdAt': '2026-12-17T08:00:00Z',
      'stops': 0,
      'parcels': 0,
    });
  });

  /// Abre o app do zero: nada em memória sobrevive, só o que está no aparelho e no servidor.
  Future<FakeAdapter> open(
    WidgetTester tester, {
    String account = 'conta-t',
    Size size = const Size(390, 844),
    double textScale = 1,
  }) async {
    await tester.pumpWidget(const SizedBox());
    return pumpApp(
      tester,
      store: InMemoryTokenStore(SessionTokens(accessToken: testAccessToken(account), refreshToken: 'r')),
      overrides: [clockProvider.overrideWithValue(() => now)],
      server: backend.handle,
      attempts: device,
      size: size,
      textScale: textScale,
    );
  }

  /// Primeira abertura, com o aparelho vazio (criado aqui para usar o relógio do teste).
  Future<FakeAdapter> install(WidgetTester tester) {
    device = InMemoryCommitAttemptStore(now: () => now);
    return open(tester);
  }

  ProviderContainer container(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
  AddressEntryController entry(WidgetTester tester) => container(tester).read(addressEntryProvider.notifier);
  AddressEntryState state(WidgetTester tester) => container(tester).read(addressEntryProvider);
  Iterable<RequestOptions> commits(FakeAdapter server) => server.requests.where((r) => r.path.endsWith('/commit'));
  Iterable<RequestOptions> recoveries(FakeAdapter server) =>
      server.requests.where((r) => r.path.endsWith('/commit-recovery'));

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    await tester.pumpAndSettle();
  }

  Future<void> addList(WidgetTester tester) async {
    entry(tester)
      ..setText(draft)
      ..chooseExisting('route-a');
    unawaited(entry(tester).submit());
    await settle(tester);
    unawaited(entry(tester).confirm(DateTime(2026, 12, 17)));
    await tester.pumpAndSettle();
  }

  Never timeout(RequestOptions r) => throw DioException(requestOptions: r, type: DioExceptionType.receiveTimeout);

  /// O servidor grava, a resposta se perde e a recuperação também não responde.
  Future<ResponseBody?> lostAnswer(RequestOptions r) async {
    if (r.path.endsWith('/commit')) {
      await backend.handleDefault(r);
      timeout(r);
    }
    return r.path.endsWith('/commit-recovery') ? timeout(r) : null;
  }

  /// O pedido nem chega ao servidor.
  Future<ResponseBody?> neverArrived(RequestOptions r) async =>
      r.path.endsWith('/commit') || r.path.endsWith('/commit-recovery') ? timeout(r) : null;

  /// Fica na dúvida, fecha e abre de novo com a rede de volta.
  Future<FakeAdapter> restartInDoubt(
    WidgetTester tester, [
    Future<ResponseBody?> Function(RequestOptions r)? failure,
  ]) async {
    await install(tester);
    backend.override = failure ?? lostAnswer;
    await addList(tester);
    expect(state(tester).commitUncertain, isTrue);
    backend.override = null;
    return open(tester);
  }

  Future<void> check(WidgetTester tester) async {
    await tester.tap(find.text('Lista sem resposta'));
    await tester.pumpAndSettle();
    expect(find.textContaining(doubt), findsOneWidget);
    await tester.tap(find.text('Conferir de novo'));
    await tester.pumpAndSettle();
  }

  testWidgets('fechar o app na dúvida não deixa refazer a mesma lista', (tester) async {
    await restartInDoubt(tester);
    await addList(tester); // a pessoa não sabe o que aconteceu e manda tudo de novo
    expect(backend.routes.single['parcels'], 2, reason: 'as 2 encomendas já estavam na rota');
    expect(state(tester).text, isEmpty, reason: 'o rascunho novo fica bloqueado');
  });

  testWidgets('ao abrir de novo, conferir recupera com os mesmos dados e mostra a rota', (tester) async {
    final server = await restartInDoubt(tester);
    expect(recoveries(server), isEmpty, reason: 'abrir o app não decide nada sozinho');
    await check(tester);

    final body = jsonDecode(recoveries(server).single.data as String) as Map;
    expect((body['routeId'], body['onDuplicateParcel']), ('route-a', 'REJECT'));
    expect(commits(server), isEmpty);
    expect(state(tester).outcome?.reconciled, isTrue);
    expect(find.text('2 encomendas adicionadas à Rota A'), findsOneWidget);
    expect(device.records, isEmpty);
    expect(backend.routes.single['parcels'], 2);
  });

  testWidgets('se nada foi gravado, a lista volta com as linhas do servidor e pode ser confirmada', (tester) async {
    await restartInDoubt(tester, neverArrived);
    await check(tester);
    expect(device.records, isEmpty);
    expect(state(tester).text, draft, reason: 'o rascunho é refeito a partir do lote');

    entry(tester).acknowledgeReview();
    unawaited(entry(tester).confirm(DateTime(2026, 12, 17)));
    await tester.pumpAndSettle();
    expect(state(tester).phase, EntryPhase.done);
    expect(backend.routes.single['parcels'], 2);
    expect(device.records, isEmpty);
  });

  testWidgets('a tentativa é guardada antes do envio e só com identificadores', (tester) async {
    await install(tester);
    Map<String, String>? atSend;
    backend.override = (r) async {
      if (r.path.endsWith('/commit')) {
        atSend = {...device.records};
      }
      return null;
    };
    await addList(tester);
    expect(atSend!.keys, ['conta-t']);
    final record = jsonDecode(atSend!.values.single) as Map;
    expect(record.keys.toSet(), {'v', 'at', 'key', 'batch', 'route', 'version', 'policy'});
    expect(atSend!.values.single, isNot(contains('Rua')));
    expect(device.records, isEmpty, reason: 'sucesso apaga o registro');
  });

  testWidgets('se o aparelho não consegue guardar, nada é enviado', (tester) async {
    final server = await install(tester);
    device.failWrites = true;
    await addList(tester);
    expect(commits(server), isEmpty);
    expect(state(tester).decisionNotice, DecisionNotice.commitNotStored);
    expect(state(tester).commitLocked, isFalse);

    device.failWrites = false;
    unawaited(entry(tester).confirm(DateTime(2026, 12, 17)));
    await tester.pumpAndSettle();
    expect(commits(server), hasLength(1));
    expect(state(tester).phase, EntryPhase.done);
  });

  testWidgets('leitura falhou ao abrir: a dúvida anterior aparece antes de qualquer envio novo', (tester) async {
    await install(tester);
    backend.override = lostAnswer;
    await addList(tester);
    backend.override = null;
    device.failReads = true;
    final server = await open(tester);
    await addList(tester);
    expect(commits(server), isEmpty);
    expect(state(tester).decisionNotice, DecisionNotice.commitNotStored);

    device.failReads = false;
    unawaited(entry(tester).confirm(DateTime(2026, 12, 17)));
    await tester.pumpAndSettle();
    expect(commits(server), isEmpty);
    expect(state(tester).restoredDoubt, isTrue);
    expect(backend.routes.single['parcels'], 2);
  });

  testWidgets('a dúvida é de uma conta: outra não vê, e ela volta com a dona', (tester) async {
    await restartInDoubt(tester);
    await open(tester, account: 'conta-b');
    expect(state(tester).commitLocked, isFalse);
    expect(find.text('Lista sem resposta'), findsNothing);
    expect(device.records.keys, ['conta-t']);

    await open(tester);
    expect(state(tester).commitUncertain, isTrue);
  });

  testWidgets('sair da conta mantém a dúvida para quando a pessoa voltar', (tester) async {
    await restartInDoubt(tester);
    unawaited(container(tester).read(appSessionProvider.notifier).logout());
    await tester.pumpAndSettle();
    expect(device.records.keys, ['conta-t']);
    await open(tester);
    expect(state(tester).commitUncertain, isTrue);
  });

  testWidgets('lote removido no servidor: explica, continua bloqueado e só a pessoa descarta', (tester) async {
    await restartInDoubt(tester);
    backend.batches.clear();
    await check(tester);
    expect(find.textContaining('O servidor não encontrou esta lista'), findsOneWidget);
    expect(state(tester).commitUncertain, isTrue);
    expect(device.records, isNotEmpty);

    entry(tester).discard();
    await tester.pumpAndSettle();
    expect(device.records, isEmpty);
    await open(tester);
    expect(state(tester).draftLocked, isFalse);
  });

  testWidgets('sem rede ao conferir, a dúvida continua e sobrevive a outra abertura', (tester) async {
    await restartInDoubt(tester);
    backend.override = neverArrived;
    await check(tester);
    expect(state(tester).commitUncertain, isTrue);
    await open(tester);
    expect(state(tester).commitUncertain, isTrue);
  });

  testWidgets('registro ilegível não libera outra confirmação após resposta perdida', (tester) async {
    await restartInDoubt(tester);
    expect(backend.routes.single['parcels'], 2);
    device.records['conta-t'] = '{"v":1,';
    final server = await open(tester);
    await addList(tester);
    expect(commits(server), isEmpty, reason: 'registro ilegível não prova que a primeira tentativa falhou');
    expect(backend.routes.single['parcels'], 2);
    expect(state(tester).draftLocked, isTrue);
  });

  testWidgets('abrir B não apaga o registro de formato desconhecido de A', (tester) async {
    await restartInDoubt(tester);
    final data = jsonDecode(device.records['conta-t']!) as Map<String, dynamic>;
    data['v'] = 99;
    final otherVersion = jsonEncode(data);
    device.records['conta-t'] = otherVersion;

    await open(tester, account: 'conta-b');
    expect(state(tester).draftLocked, isFalse);
    expect(device.records['conta-t'], otherVersion);

    await open(tester);
    expect(state(tester).draftLocked, isTrue);
  });

  testWidgets('registro ilegível: a tela explica, e só o descarte confirmado libera', (tester) async {
    await restartInDoubt(tester);
    device.records['conta-t'] = 'não é json';
    final server = await open(tester, size: const Size(320, 700), textScale: 2);
    await tester.tap(find.text('Lista sem resposta'));
    await tester.pumpAndSettle();
    expect(find.textContaining('o app não consegue mais ler'), findsOneWidget);
    expect(find.textContaining('não é json'), findsNothing);
    expect(tester.takeException(), isNull);

    Future<void> discard() async {
      await tester.scrollUntilVisible(
        find.text('Descartar esta pendência'),
        150,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.ensureVisible(find.text('Descartar esta pendência'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Descartar esta pendência'));
      await tester.pumpAndSettle();
      expect(find.textContaining('podem ficar duplicadas'), findsOneWidget);
    }

    await discard();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(state(tester).draftLocked, isTrue);

    device.failWrites = true; // o aparelho não apagou: continua bloqueado
    await discard();
    await tester.tap(find.text('Descartar'));
    await tester.pumpAndSettle();
    expect(state(tester).draftLocked, isTrue);
    expect(state(tester).decisionNotice, DecisionNotice.recordNotErased);

    device.failWrites = false;
    await discard();
    await tester.tap(find.text('Descartar'));
    await tester.pumpAndSettle();
    expect(state(tester).draftLocked, isFalse);
    expect(device.records, isEmpty);
    expect(commits(server), isEmpty);
    expect(recoveries(server), isEmpty, reason: 'sem os dados, não há o que perguntar');
  });

  testWidgets('leitura falhou ao abrir e o registro é ilegível: o rascunho novo fica guardado', (tester) async {
    await restartInDoubt(tester);
    device
      ..records['conta-t'] = 'não é json'
      ..failReads = true;
    final server = await open(tester);
    await addList(tester);
    device.failReads = false;
    unawaited(entry(tester).confirm(DateTime(2026, 12, 17)));
    await tester.pumpAndSettle();
    expect((state(tester).recordUnreadable, state(tester).text), (true, draft));
    expect(commits(server), isEmpty);

    unawaited(entry(tester).discardRecord());
    await tester.pumpAndSettle();
    expect((state(tester).confirmable, state(tester).text), (true, draft));
  });

  testWidgets('leitura falhou ao abrir: resolvida a dúvida, a lista nova volta para conferência', (tester) async {
    await restartInDoubt(tester);
    device.failReads = true;
    final server = await open(tester);
    await addList(tester);
    device.failReads = false;
    unawaited(entry(tester).confirm(DateTime(2026, 12, 17)));
    await tester.pumpAndSettle();
    expect(state(tester).restoredDoubt, isTrue);
    unawaited(entry(tester).checkCommit());
    await tester.pumpAndSettle();
    expect(state(tester).phase, EntryPhase.done);

    entry(tester).finish();
    await tester.pumpAndSettle();
    expect((state(tester).text, state(tester).target), (draft, null));
    expect(state(tester).confirmable, isFalse, reason: 'pode ser a mesma lista: exige nova conferência');
    await tester.tap(find.text('Endereços em conferência'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Se for a mesma que você acabou de conferir, descarte'), findsOneWidget);
    expect(commits(server), isEmpty);
  });

  testWidgets('outro aparelho gravou em outra rota: mostra o destino, sem dar sucesso a esta tentativa', (
    tester,
  ) async {
    await restartInDoubt(tester, neverArrived);
    backend.routes.add({...backend.routes.single, 'id': 'route-b', 'name': 'Rota B'});
    backend.batches['batch-1']!
      ..['committedRouteId'] = 'route-b'
      ..['version'] = 1;
    await check(tester);
    expect(state(tester).linkedRoute?.name, 'Rota B');
    expect(state(tester).outcome, isNull);
    expect(device.records, isEmpty);
  });

  testWidgets('resposta de recuperação que chega depois de trocar de conta não apaga nada', (tester) async {
    await install(tester);
    final session = container(tester).read(tokenStoreProvider);
    backend.override = lostAnswer;
    await addList(tester);
    final hold = Completer<void>();
    backend.override = (r) async {
      if (r.path.endsWith('/commit-recovery')) {
        await hold.future;
      }
      return null;
    };
    unawaited(entry(tester).checkCommit());
    await tester.pump();
    unawaited(session.start(SessionTokens(accessToken: testAccessToken('conta-b'), refreshToken: 'rb')));
    await tester.pump();
    hold.complete();
    await settle(tester);
    expect(device.records.keys, ['conta-t']);
    expect(state(tester).draftLocked, isFalse);
  });

  testWidgets('registro vencido da própria conta segue a política de retenção atual', (tester) async {
    await restartInDoubt(tester);
    now = now.add(CommitAttemptStore.retention);
    await open(tester);
    expect(state(tester).draftLocked, isFalse);
    expect(device.records, isEmpty);
  });

  testWidgets('recusa do servidor apaga o registro', (tester) async {
    await install(tester);
    backend.override = (r) async => r.path.endsWith('/commit')
        ? problem(
            409,
            'PARCEL_ALREADY_IN_ROUTE',
            extra: {
              'lineNos': [1],
            },
          )
        : null;
    await addList(tester);
    expect(state(tester).commitLocked, isFalse);
    expect(device.records, isEmpty);
  });

  testWidgets('a dúvida restaurada cabe em 320 pt com texto 2.0x', (tester) async {
    await restartInDoubt(tester);
    backend.batches.clear();
    await open(tester, size: const Size(320, 700), textScale: 2);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Lista sem resposta'));
    await tester.pumpAndSettle();
    unawaited(entry(tester).checkCommit());
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Conferir de novo'), 150, scrollable: find.byType(Scrollable).last);
    expect(find.textContaining('O servidor não encontrou esta lista'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
