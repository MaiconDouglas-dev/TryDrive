import 'dart:async';
import 'dart:convert';

import 'package:delivery_intelligence/app/router.dart';
import 'package:delivery_intelligence/app/routes.dart';
import 'package:delivery_intelligence/core/api/api_providers.dart';
import 'package:delivery_intelligence/core/api/generated/delivery_api.dart';
import 'package:delivery_intelligence/core/session/token_store.dart';
import 'package:delivery_intelligence/features/address_entry/application/address_entry_controller.dart';
import 'package:delivery_intelligence/features/address_entry/domain/correction_match.dart';
import 'package:delivery_intelligence/features/address_entry/domain/stop_review.dart';
import 'package:delivery_intelligence/features/address_entry/presentation/line_review_sheet.dart';
import 'package:delivery_intelligence/features/routes/application/home_providers.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/app_harness.dart';
import '../../support/fake_adapter.dart';
import '../../support/fake_delivery_backend.dart';

/// CTO REVIEW 014-A: local, grupo e busca na conferência. Servidor simulado, dados sintéticos.
const two = 'Rua A, 1\nRua A, 1';
const three = 'Rua A, 1\nRua A, 1\nRua A, 1';

Map<String, Object?> candidate(int rank, String street, {int? number, String? cep, List<String> reasons = const []}) =>
    {
      'rank': rank,
      'lat': -23.5 - rank / 100,
      'lng': -46.6,
      'precision': 'ROOFTOP',
      'confidence': 0.7,
      'matchedStreet': street,
      'matchedNumber': number,
      'postalCode': cep,
      'locality': 'São Paulo',
      'reasons': reasons,
      'provider': 'CNEFE',
    };

final memory = {
  'rank': 0,
  'lat': -23.1,
  'lng': -46.1,
  'precision': 'USER_MEMORY',
  'reasons': ['FROM_USER_MEMORY', 'MEMORY_NEEDS_CONFIRMATION', 'COMPLEMENT_DIFFERS'],
  'provider': 'USER_MEMORY',
};

void main() {
  late FakeDeliveryBackend backend;
  late FakeAdapter server;

  setUp(() => backend = FakeDeliveryBackend());

  ProviderContainer container(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
  AddressEntryController entry(WidgetTester tester) => container(tester).read(addressEntryProvider.notifier);
  AddressEntryState state(WidgetTester tester) => container(tester).read(addressEntryProvider);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    await tester.pump();
  }

  Future<void> run(WidgetTester tester, Future<void> action) async {
    unawaited(action);
    await settle(tester);
  }

  /// Sobe o app, verifica [text] e abre a conferência.
  Future<void> review(
    WidgetTester tester,
    String text, {
    Size size = const Size(390, 844),
    double textScale = 1,
    Brightness brightness = Brightness.light,
  }) async {
    server = await pumpApp(
      tester,
      store: InMemoryTokenStore(testTokens),
      size: size,
      textScale: textScale,
      brightness: brightness,
      overrides: [
        clockProvider.overrideWithValue(() => DateTime(2026, 12, 17, 10)),
        if (brightness == Brightness.dark) followSystemTheme,
      ],
      server: backend.handle,
    );
    entry(tester).setText(text);
    await run(tester, entry(tester).submit());
    // Resposta grande (500 linhas): o Dio a decodifica em outro isolate, fora do relógio simulado.
    for (var i = 0; i < 20 && state(tester).phase != EntryPhase.reviewed; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await settle(tester);
    }
    unawaited(container(tester).read(routerProvider).push(AppRoutes.entryReview));
    await tester.pumpAndSettle();
  }

  Iterable<RequestOptions> puts() => server.requests.where((r) => r.method == 'PUT');
  Iterable<RequestOptions> gets() =>
      server.requests.where((r) => r.method == 'GET' && r.path == '/api/v1/imports/batch-1');
  Iterable<RequestOptions> creates() => server.requests.where((r) => r.method == 'POST' && r.path == '/api/v1/imports');
  Map<String, Object?> body(RequestOptions r) =>
      (r.data is String ? jsonDecode(r.data as String) : r.data) as Map<String, Object?>;
  DioException lost(RequestOptions r) => DioException(requestOptions: r, type: DioExceptionType.receiveTimeout);
  Map<String, Object?> serverLine(int no) =>
      (backend.batches['batch-1']!['lines'] as List).cast<Map<String, Object?>>()[no - 1];

  /// Rola a lista visível até [finder] aparecer.
  Future<void> reveal(WidgetTester tester, Finder finder) async {
    final list = find.descendant(of: find.byType(ListView).last, matching: find.byType(Scrollable)).first;
    final position = tester.state<ScrollableState>(list).position..jumpTo(0);
    await tester.pump();
    while (finder.evaluate().isEmpty && position.pixels < position.maxScrollExtent) {
      position.jumpTo((position.pixels + 200).clamp(0, position.maxScrollExtent));
      await tester.pump();
    }
    await tester.ensureVisible(finder.first);
    await tester.pumpAndSettle();
  }

  Future<void> tapOn(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await settle(tester);
  }

  Finder groupTile(String lines) => find.textContaining('linhas $lines');

  group('grupos', () {
    setUp(() => backend.groupsNeedConfirmation = true);

    testWidgets('confirmar: uma parada, duas encomendas, uma gravação por membro com a versão nova', (tester) async {
      await review(tester, two);
      expect(find.text('2 encomendas ativas · 1 parada prevista · 1 pendência'), findsOneWidget);
      expect(state(tester).confirmable, isFalse);
      await tapOn(tester, groupTile('1, 2'));
      expect(puts(), isEmpty, reason: 'abrir não decide nada');
      await tapOn(tester, find.text('Confirmar mesma parada'));

      expect(puts().map(body), [
        {'resolution': 'PENDING', 'confirmGroup': true, 'version': 0},
        {'resolution': 'PENDING', 'confirmGroup': true, 'version': 1},
      ]);
      expect(find.text('2 encomendas ativas · 1 parada prevista · nenhuma pendência'), findsOneWidget);
      expect(state(tester).confirmable, isTrue);
      expect(creates(), hasLength(1));

      await reveal(tester, find.text('Criar rota e adicionar'));
      await tapOn(tester, find.text('Criar rota e adicionar'));
      expect((backend.routes.single['stops'], backend.routes.single['parcels']), (1, 2));
    });

    testWidgets('separar: duas paradas e duas encomendas', (tester) async {
      await review(tester, two);
      await tapOn(tester, groupTile('1, 2'));
      await tapOn(tester, find.text('Separar esta encomenda').last);
      expect(puts().map(body).single, {'resolution': 'PENDING', 'standalone': true, 'version': 0});
      expect(find.text('2 encomendas ativas · 2 paradas previstas · nenhuma pendência'), findsOneWidget);
      expect(find.textContaining('Parada separada por você'), findsOneWidget);
      expect(state(tester).confirmable, isTrue);
      expect(creates(), hasLength(1));
    });

    testWidgets('três membros e falha na segunda escrita: mantém a primeira, confere e não reenvia', (tester) async {
      await review(tester, three);
      final before = gets().length;
      backend.override = (r) async {
        if (r.method == 'PUT' && puts().length == 2) {
          throw lost(r);
        }
        return null;
      };
      await run(tester, entry(tester).confirmGroup([1, 2, 3]));
      expect(puts(), hasLength(2), reason: 'para na falha');
      expect(gets().length, before + 1, reason: 'consulta o mesmo lote uma vez');
      expect(state(tester).decisionNotice, DecisionNotice.notSaved);
      expect(state(tester).confirmable, isFalse);
      expect(
        [
          for (final n in [1, 2, 3]) serverLine(n)['groupConfirmed'] ?? false,
        ],
        [true, false, false],
      );

      backend.override = null;
      await run(tester, entry(tester).confirmGroup([1, 2, 3]));
      expect(puts().skip(2).map((r) => r.path.split('/').last), ['2', '3'], reason: 'só o que falta');
      expect(state(tester).batch!.readyToCommit, isTrue);
      expect(state(tester).batch!.stats!.stops, 1);
      expect(state(tester).activeLines, 3);
    });

    testWidgets('segunda escrita gravada com resposta perdida: reconhece, sem repetir a gravação', (tester) async {
      await review(tester, two);
      backend.override = (r) async {
        if (r.method == 'PUT' && puts().length == 2) {
          await backend.handleDefault(r);
          throw lost(r);
        }
        return null;
      };
      await run(tester, entry(tester).confirmGroup([1, 2]));
      expect(puts(), hasLength(2));
      expect(state(tester).decisionNotice, DecisionNotice.saved);
      expect(state(tester).batch!.readyToCommit, isTrue);
      expect(state(tester).confirmable, isFalse, reason: 'pede nova conferência');
      entry(tester).acknowledgeReview();
      expect(state(tester).confirmable, isTrue);
    });

    testWidgets('grupo mudou em outro aparelho: conflito para a sequência e pede nova conferência', (tester) async {
      await review(tester, three);
      serverLine(3)['standalone'] = true;
      backend.batches['batch-1']!['version'] = 5;
      await run(tester, entry(tester).confirmGroup([1, 2, 3]));
      expect(puts(), hasLength(1));
      expect(state(tester).reviewAgain, isTrue);
      expect(state(tester).batch!.stopGroups!.first.lineNos, [1, 2]);
      await run(tester, entry(tester).confirmGroup([1, 2, 3]));
      expect(puts(), hasLength(1), reason: 'o grupo visto não existe mais');
      expect(state(tester).decisionNotice, DecisionNotice.groupChanged);
    });

    testWidgets('campos corrigidos (FIXED) e problema de texto não passam junto com a decisão', (tester) async {
      await review(tester, 'Rua A, 1\nRua Z, 9');
      await run(tester, entry(tester).correctLine(2, 'Logradouro: Rua A | Número: 1 | Complemento: Apto 8'));
      await run(tester, entry(tester).separateLine(2));
      expect(body(puts().last), {
        'resolution': 'FIXED',
        'fields': {'street': 'Rua A', 'number': '1', 'complement': 'Apto 8'},
        'standalone': true,
        'version': 1,
      });
      expect(serverLine(2)['fields'], containsPair('complement', 'Apto 8'));
    });

    testWidgets('membro com texto pendente: o grupo espera', (tester) async {
      backend.reviewIssues = {2: 'INVALID_CEP'};
      await review(tester, two);
      await run(tester, entry(tester).confirmGroup([1, 2]));
      await run(tester, entry(tester).separateLine(1));
      expect(puts(), isEmpty);
      await tapOn(tester, groupTile('1, 2'));
      expect(find.text('Confirmar mesma parada'), findsNothing);
      expect(find.textContaining('Resolva antes o texto e o local'), findsOneWidget);
    });

    testWidgets('toque duplo e linha retirada: uma sequência só, e a linha retirada fica à vista', (tester) async {
      await review(tester, three);
      final c = entry(tester);
      await run(
        tester,
        Future.wait([
          c.confirmGroup([1, 2, 3]),
          c.confirmGroup([1, 2, 3]),
        ]),
      );
      expect(puts(), hasLength(3));
      await run(tester, c.correctLine(3, ''));
      await reveal(tester, find.text('RETIRADAS DA LISTA'));
      expect(state(tester).activeLines, 2);
      await run(tester, c.correctLine(1, ''));
      await run(tester, c.correctLine(2, ''));
      expect(state(tester).activeLines, 0);
      expect(state(tester).confirmable, isFalse, reason: 'lista vazia');
      expect(find.byTooltip('Buscar rua ou número'), findsNothing);
      final sent = puts().length;
      await run(tester, c.confirmGroup([1, 2]));
      expect(puts(), hasLength(sent));
    });
  });

  group('local', () {
    setUp(() {
      backend
        ..finalGeo = ((no) => no == 1 ? 'AMBIGUOUS' : 'LOCATED')
        ..candidates = {
          1: [candidate(0, 'RUA A', number: 1, cep: '01000000'), candidate(1, 'RUA A', number: 1, cep: '02000000')],
        };
    });

    CandidateView offered(WidgetTester tester, int rank) =>
        lineOf(state(tester).batch, 1)!.geo!.candidates!.firstWhere((c) => c.rank == rank);

    testWidgets('candidato zero: nada pré-escolhido, corpo, versão, aviso e consulta ao lote', (tester) async {
      backend.locationWarnings = ['SNAP_FLAG'];
      await review(tester, 'Rua A, 1\nRua B, 2');
      final before = gets().length;
      await reveal(tester, find.textContaining('Mais de um local possível'));
      await tapOn(tester, find.textContaining('Mais de um local possível'));
      FilledButton use() => tester.widget(find.widgetWithText(FilledButton, 'Usar este local'));
      expect(use().onPressed, isNull, reason: 'nenhuma escolha automática');
      await tapOn(tester, find.textContaining('01000000'));
      expect(puts(), isEmpty);
      await tapOn(tester, find.text('Usar este local'));

      expect(puts().single.path, '/api/v1/imports/batch-1/lines/1/location');
      expect(body(puts().single), {'candidateRank': 0, 'remember': false, 'version': 0});
      expect(gets().length, before + 1);
      expect(creates(), hasLength(1));
      expect(find.textContaining('um pouco longe da rua'), findsOneWidget);
      expect(state(tester).confirmable, isTrue);
    });

    testWidgets('resposta perdida depois de gravar: comprova pelo lote; antes de gravar: avisa', (tester) async {
      await review(tester, 'Rua A, 1');
      var record = false;
      backend.override = (r) async {
        if (r.method == 'PUT') {
          if (record) {
            await backend.handleDefault(r);
          }
          throw lost(r);
        }
        return null;
      };
      await run(tester, entry(tester).chooseCandidate(1, offered(tester, 1)));
      expect(state(tester).decisionNotice, DecisionNotice.notSaved);
      expect(needsLocation(lineOf(state(tester).batch, 1)!), isTrue);
      record = true;
      await run(tester, entry(tester).chooseCandidate(1, offered(tester, 1)));
      expect(state(tester).decisionNotice, DecisionNotice.saved);
      expect(puts(), hasLength(2), reason: 'um por toque');
    });

    testWidgets('gravou e a consulta falhou: bloqueia até conferir, sem repetir a gravação', (tester) async {
      await review(tester, 'Rua A, 1');
      backend.override = (r) async =>
          r.method == 'GET' && r.path.startsWith('/api/v1/imports/') ? problem(503, 'UNAVAILABLE') : null;
      await run(tester, entry(tester).chooseCandidate(1, offered(tester, 0)));
      expect(state(tester).sync, BatchSync.failed);
      expect(state(tester).confirmable, isFalse);
      await run(tester, entry(tester).chooseCandidate(1, offered(tester, 0)));
      expect(puts(), hasLength(1));
      backend.override = null;
      await reveal(tester, find.text('Conferir de novo'));
      await tapOn(tester, find.text('Conferir de novo'));
      expect(state(tester).decisionNotice, DecisionNotice.saved);
      expect(puts(), hasLength(1));
    });

    testWidgets('outro aparelho escolheu outro local: vale o do servidor', (tester) async {
      await review(tester, 'Rua A, 1');
      final chosen = offered(tester, 0);
      final other = await backend.handleDefault(
        RequestOptions(
          path: '/api/v1/imports/batch-1/lines/1/location',
          method: 'PUT',
          data: {'candidateRank': 1, 'version': 0},
        ),
      );
      expect(other.statusCode, 200);
      await run(tester, entry(tester).chooseCandidate(1, chosen));
      expect(state(tester).decisionNotice, DecisionNotice.notSaved);
      expect(state(tester).reviewAgain, isTrue);
      expect(lineOf(state(tester).batch, 1)!.geo!.location!.lat, -23.51);
      expect(puts(), hasLength(1));
    });

    for (final (status, code, message) in [
      (422, 'LOCATION_NOT_ROUTABLE', 'longe demais de uma rua'),
      (503, 'ROUTING_UNAVAILABLE', 'nada foi salvo'),
    ]) {
      testWidgets('$status $code: explica e deixa escolher de novo', (tester) async {
        await review(tester, 'Rua A, 1');
        final before = gets().length;
        backend.override = (r) async => r.method == 'PUT' ? problem(status, code) : null;
        await run(tester, entry(tester).chooseCandidate(1, offered(tester, 0)));
        expect(find.textContaining(message), findsOneWidget);
        expect(gets().length, before);
        expect(state(tester).canDecide, isTrue);
      });
    }

    testWidgets('lote já usado: bloqueia e mostra a rota real', (tester) async {
      await review(tester, 'Rua A, 1');
      backend.routes.add({
        'id': 'route-9',
        'serviceDate': '2026-12-17',
        'name': 'Rota do outro aparelho',
        'createdAt': '2026-12-17T08:00:00Z',
        'stops': 1,
        'parcels': 1,
      });
      backend.batches['batch-1']!['committedRouteId'] = 'route-9';
      await run(tester, entry(tester).chooseCandidate(1, offered(tester, 0)));
      expect(state(tester).linkedRoute!.name, 'Rota do outro aparelho');
      expect(state(tester).decision, isNull);
      await run(tester, entry(tester).acceptLine(1));
      expect(puts(), hasLength(1));
    });

    testWidgets('troca de conta com a gravação em andamento e com o painel aberto', (tester) async {
      await review(tester, 'Rua A, 1');
      await reveal(tester, find.textContaining('Mais de um local possível'));
      await tapOn(tester, find.textContaining('Mais de um local possível'));
      final hold = Completer<void>();
      backend.override = (r) async {
        if (r.method == 'PUT') {
          await hold.future;
        }
        return null;
      };
      final c = container(tester);
      unawaited(c.read(addressEntryProvider.notifier).chooseCandidate(1, offered(tester, 0)));
      await tester.pump();
      expect(c.read(addressEntryProvider).busy, isTrue);
      c.invalidate(sessionGenerationProvider);
      c.read(sessionGenerationProvider);
      c.invalidate(addressEntryProvider);
      expect(c.read(addressEntryProvider).batch, isNull);
      final before = gets().length;
      hold.complete();
      await settle(tester);
      expect(find.byType(LineReviewSheet), findsNothing);
      expect(c.read(addressEntryProvider).hasDraft, isFalse, reason: 'a resposta antiga não volta');
      expect(gets().length - before, lessThanOrEqualTo(1));
    });

    testWidgets('memória explicada; opções iguais não podem ser escolhidas', (tester) async {
      backend.candidates = {
        1: [
          memory,
          candidate(1, 'RUA A', reasons: ['NUMBER_NOT_FOUND']),
          candidate(2, 'RUA A', reasons: ['NUMBER_NOT_FOUND']),
        ],
      };
      await review(tester, 'Rua A, 1');
      await reveal(tester, find.textContaining('Mais de um local possível'));
      await tapOn(tester, find.textContaining('Mais de um local possível'));
      expect(find.text('Local que você já usou'), findsOneWidget);
      expect(find.textContaining('visível só para você'), findsOneWidget);
      expect(find.textContaining('sem dados para diferenciar'), findsOneWidget);
      await tapOn(tester, find.text('RUA A').first);
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Usar este local')).onPressed, isNull);
      expect(find.text('Corrigir endereço'), findsOneWidget);
      expect(find.text('Retirar da lista'), findsOneWidget);
    });

    for (final (geo, text) in [
      ('NOT_FOUND', 'não foi encontrado'),
      ('OUT_OF_COVERAGE', 'fora da área atendida'),
      ('FAILED', 'A busca do local falhou'),
    ]) {
      testWidgets('$geo sem candidatos: corrigir ou retirar, sem ponto inventado', (tester) async {
        backend
          ..finalGeo = ((_) => geo)
          ..candidates = {};
        await review(tester, 'Rua A, 1');
        await reveal(tester, find.text('Rua A, 1'));
        await tapOn(tester, find.text('Rua A, 1'));
        expect(find.textContaining(text), findsOneWidget);
        expect(find.text('Usar este local'), findsNothing);
        await tapOn(tester, find.text('Retirar da lista'));
        expect(body(puts().single)['resolution'], 'IGNORED');
        expect(find.text('RETIRADAS DA LISTA'), findsOneWidget);
      });
    }
  });

  // CTO REVIEW 014-A-R1, item 1: a gravação foi pedida e a consulta que diria o resultado falhou.
  group('decisão em dúvida', () {
    setUp(() {
      backend
        ..finalGeo = ((no) => no == 1 ? 'AMBIGUOUS' : 'LOCATED')
        ..candidates = {
          1: [candidate(0, 'RUA A', number: 1, cep: '01000000'), candidate(1, 'RUA A', number: 1, cep: '02000000')],
        };
    });

    bool isBatchGet(RequestOptions r) => r.method == 'GET' && r.path == '/api/v1/imports/batch-1';

    /// Escolhe o local da linha 1; a consulta falha. [saved]: o servidor gravou (só a resposta se perdeu, se for o caso).
    Future<void> doubt(WidgetTester tester, {bool saved = true}) async {
      await review(tester, 'Rua A, 1\nRua B, 2');
      entry(tester).chooseNew(DateTime(2026, 12, 17));
      await tester.pump();
      backend.override = (r) async {
        if (r.method == 'PUT' && !saved) {
          throw lost(r);
        }
        return isBatchGet(r) ? problem(503, 'UNAVAILABLE') : null;
      };
      await run(tester, entry(tester).chooseCandidate(1, lineOf(state(tester).batch, 1)!.geo!.candidates!.first));
      expect(state(tester).sync, BatchSync.failed);
      expect(state(tester).decision, isA<ChooseCandidate>());
    }

    /// Lote, versão, linhas, destino e intenção.
    Object kept(WidgetTester tester) {
      final s = state(tester);
      return (s.batch, s.batch?.version, s.text, s.lineNos?.join(','), s.target, s.decision, s.sync, s.phase);
    }

    final attempts = <String, FutureOr<void> Function(AddressEntryController c)>{
      'corrigir a linha': (c) => c.correctLine(1, 'Rua X, 9'),
      'corrigir outra linha': (c) => c.correctLine(2, 'Rua X, 9'),
      'remover a linha': (c) => c.correctLine(1, ''),
      'remover outra linha': (c) => c.correctLine(2, ''),
      'editar o texto inteiro ou colar': (c) => c.setText('Rua Nova, 1'),
      'trocar uma linha do rascunho': (c) => c.replaceLine(1, 'Rua Nova, 1'),
      'digitar um endereço': (c) => c.appendLine('Rua Nova, 1'),
      'ler etiqueta': (c) => c.appendScanned(['Rua Nova, 1']),
      'escolher rota existente': (c) => c.chooseExisting('route-9'),
      'escolher rota nova': (c) => c.chooseNew(DateTime(2026, 12, 18)),
      'esquecer o destino': (c) => c.clearTarget(),
      'reenviar a lista': (c) => c.submit(),
      'repetir a localização': (c) => c.retryGeocoding(),
      'confirmar': (c) => c.confirm(DateTime(2026, 12, 17)),
    };
    for (final MapEntry(key: name, value: attempt) in attempts.entries) {
      testWidgets('$name: nada muda e nada é enviado', (tester) async {
        await doubt(tester);
        final (before, sent) = (kept(tester), server.requests.length);
        await run(tester, Future.sync(() => attempt(entry(tester))));
        expect(kept(tester), before);
        expect(server.requests.length, sent);
      });
    }

    testWidgets('tela: linhas e texto não abrem edição; colar, digitar e ler levam à conferência', (tester) async {
      await doubt(tester);
      for (final text in ['Rua A, 1', 'Rua B, 2']) {
        await reveal(tester, find.text(text));
        await tapOn(tester, find.text(text));
        expect(find.byType(Dialog), findsNothing);
        expect(find.byType(LineReviewSheet), findsNothing);
      }
      await reveal(tester, find.text('Corrigir no texto'));
      await tapOn(tester, find.text('Corrigir no texto'));
      expect(find.text('Conferir endereços'), findsOneWidget, reason: 'continua na conferência');
      final before = kept(tester);
      for (final path in [AppRoutes.entryPaste, AppRoutes.entryForm, AppRoutes.entryLabel]) {
        unawaited(container(tester).read(routerProvider).push(path));
        await tester.pumpAndSettle();
        expect(find.byType(TextField), findsNothing, reason: path);
        expect(find.textContaining('pode já estar em uma rota'), findsNothing, reason: 'não é essa a dúvida');
        await tapOn(tester, find.text('Revisar lista').last);
        expect(find.text('Conferir de novo'), findsOneWidget, reason: path);
      }
      expect(kept(tester), before);
    });

    testWidgets('"Conferir de novo": uma consulta por toque, falha de novo e recupera', (tester) async {
      await doubt(tester);
      final before = kept(tester);
      var count = server.requests.length;
      for (var i = 0; i < 2; i++) {
        await reveal(tester, find.text('Conferir de novo'));
        await tapOn(tester, find.text('Conferir de novo'));
        expect(server.requests.length, ++count);
        expect(isBatchGet(server.requests.last), isTrue);
        expect(kept(tester), before);
      }
      backend.override = null;
      final c = entry(tester);
      await run(tester, Future.wait([c.resyncBatch(), c.resyncBatch()]));
      expect(server.requests.length, ++count, reason: 'toque duplo: uma consulta');
      expect(state(tester).decisionNotice, DecisionNotice.saved);
      expect(state(tester).decision, isNull);
      expect(state(tester).reviewAgain, isTrue);
      expect(puts().map(body), [
        {'candidateRank': 0, 'remember': false, 'version': 0},
      ]);
      expect(creates(), hasLength(1));

      // Segue normalmente, sobre a versão do servidor.
      c.acknowledgeReview();
      expect(state(tester).confirmable, isTrue);
      await run(tester, c.correctLine(2, 'Rua B, 20'));
      expect(body(puts().last), containsPair('version', 1));
      c.setText('Rua Nova, 1');
      expect(state(tester).text, 'Rua Nova, 1');
    });

    testWidgets('perdida antes de gravar: a recuperação avisa e não reenvia', (tester) async {
      await doubt(tester, saved: false);
      final before = kept(tester);
      await run(tester, entry(tester).correctLine(1, ''));
      entry(tester).setText('Rua Nova, 1');
      expect(kept(tester), before);
      backend.override = null;
      await run(tester, entry(tester).resyncBatch());
      expect(state(tester).decisionNotice, DecisionNotice.notSaved);
      expect(needsLocation(lineOf(state(tester).batch, 1)!), isTrue);
      expect(state(tester).text, 'Rua A, 1\nRua B, 2');
      expect(state(tester).canDecide, isTrue);
      expect(puts(), hasLength(1));
      expect(creates(), hasLength(1));
    });

    testWidgets('sair e voltar mantém; descartar avisa e só então apaga', (tester) async {
      await doubt(tester);
      final before = kept(tester);
      container(tester).read(routerProvider).go(AppRoutes.home);
      await settle(tester);
      expect(kept(tester), before);
      unawaited(container(tester).read(routerProvider).push(AppRoutes.entryReview));
      await tester.pumpAndSettle();
      await tapOn(tester, find.byTooltip('Descartar'));
      expect(find.textContaining('ainda não sabe se a última escolha foi salva'), findsOneWidget);
      await tapOn(tester, find.text('Cancelar'));
      expect(kept(tester), before);
      await tapOn(tester, find.byTooltip('Descartar'));
      await tapOn(tester, find.text('Descartar'));
      expect(state(tester).hasDraft, isFalse);
    });

    testWidgets('a consulta mostra o lote já usado: vale a rota real', (tester) async {
      await doubt(tester);
      backend.override = null;
      backend.routes.add({'id': 'route-9', 'serviceDate': '2026-12-17', 'name': 'Outra', 'stops': 1, 'parcels': 1});
      backend.batches['batch-1']!['committedRouteId'] = 'route-9';
      await run(tester, entry(tester).resyncBatch());
      expect(state(tester).linkedRoute!.id, 'route-9');
      entry(tester).setText('Rua Nova, 1');
      expect(state(tester).text, 'Rua A, 1\nRua B, 2');
    });

    testWidgets('resposta tardia da consulta depois de trocar de conta não volta', (tester) async {
      await doubt(tester);
      final hold = Completer<void>();
      backend.override = (r) async {
        if (isBatchGet(r)) {
          await hold.future;
        }
        return null;
      };
      final c = container(tester);
      unawaited(c.read(addressEntryProvider.notifier).resyncBatch());
      await tester.pump();
      c.invalidate(addressEntryProvider);
      c.read(addressEntryProvider);
      await tester.pump(); // a sessão nova lê primeiro se tem confirmação sem resultado (US-1220)
      c.read(addressEntryProvider.notifier).setText('Rua da outra conta, 5');
      hold.complete();
      await settle(tester);
      final now = c.read(addressEntryProvider);
      expect((now.text, now.batch, now.decision, now.sync), ('Rua da outra conta, 5', null, null, BatchSync.inSync));
    });
  });

  // CTO REVIEW 014-A-R1, item 2: o aviso é do ponto escolhido, não do número da linha.
  group('aviso de local longe da rua', () {
    final notice = find.textContaining('um pouco longe da rua');

    Future<void> flagged(WidgetTester tester) async {
      backend
        ..finalGeo = ((no) => no == 1 ? 'AMBIGUOUS' : 'LOCATED')
        ..candidates = {
          1: [candidate(0, 'RUA A', number: 1, cep: '01000000'), candidate(1, 'RUA A', number: 1, cep: '02000000')],
        }
        ..locationWarnings = ['SNAP_FLAG'];
      await review(tester, 'Rua A, 1\nRua B, 2');
      await run(tester, entry(tester).chooseCandidate(1, lineOf(state(tester).batch, 1)!.geo!.candidates!.first));
    }

    Future<void> otherDevice(int rank) => backend.handleDefault(
      RequestOptions(path: '/api/v1/imports/batch-1/lines/1/location', method: 'PUT', data: {'candidateRank': rank}),
    );

    testWidgets('endereço corrigido: o aviso não passa para o local novo', (tester) async {
      await flagged(tester);
      expect(notice, findsOneWidget);
      backend.finalGeo = (_) => 'LOCATED';
      await run(tester, entry(tester).correctLine(1, 'Rua Z, 9'));
      expect(find.text('Rua Z, 9'), findsOneWidget);
      expect(notice, findsNothing);
    });

    testWidgets('outro aparelho mudou o ponto: o aviso sai', (tester) async {
      await flagged(tester);
      await otherDevice(1);
      await run(tester, entry(tester).refresh());
      expect(lineOf(state(tester).batch, 1)!.geo!.location!.lat, -23.51);
      expect(notice, findsNothing);
    });

    testWidgets('linha retirada: o aviso sai', (tester) async {
      await flagged(tester);
      await run(tester, entry(tester).correctLine(1, ''));
      expect(find.text('RETIRADAS DA LISTA'), findsOneWidget);
      expect(notice, findsNothing);
    });

    testWidgets('mudar outra linha, ou nada mudar, mantém o aviso', (tester) async {
      await flagged(tester);
      await run(tester, entry(tester).refresh());
      expect(notice, findsOneWidget);
      await run(tester, entry(tester).correctLine(2, 'Rua B, 20'));
      expect(notice, findsOneWidget);
      await run(tester, entry(tester).correctLine(2, ''));
      expect(notice, findsOneWidget);
    });

    testWidgets('consulta falhou depois do aviso: só aparece se o servidor mostrar o mesmo ponto', (tester) async {
      for (final changed in [false, true]) {
        backend = FakeDeliveryBackend();
        backend.override = (r) async => r.method == 'GET' && r.path == '/api/v1/imports/batch-1' && puts().isNotEmpty
            ? problem(503, 'UNAVAILABLE')
            : null;
        await flagged(tester);
        expect(state(tester).sync, BatchSync.failed);
        expect(notice, findsNothing, reason: 'o local ainda não foi comprovado');
        if (changed) {
          await otherDevice(1);
        }
        backend.override = null;
        await run(tester, entry(tester).resyncBatch());
        expect(notice, changed ? findsNothing : findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('resposta do PUT perdida: o ponto é reconhecido e nenhum aviso é inventado', (tester) async {
      backend.override = (r) async {
        if (r.method == 'PUT') {
          await backend.handleDefault(r);
          throw lost(r);
        }
        return null;
      };
      await flagged(tester);
      expect(state(tester).decisionNotice, DecisionNotice.saved);
      expect(notice, findsNothing);
    });
  });

  group('texto', () {
    testWidgets('aceitar só com a concordância e quando todas as ocorrências permitem', (tester) async {
      backend.reviewIssues = {1: 'MISSING_NUMBER'};
      await review(tester, 'Rua A');
      await reveal(tester, find.text('Rua A'));
      await tapOn(tester, find.text('Rua A'));
      await tapOn(tester, find.text('Aceitar como está'));
      expect(body(puts().single), {'resolution': 'ACCEPTED', 'version': 0});
      expect(state(tester).confirmable, isTrue);
    });

    LineResponse line(Map<String, Object?> json) => LineResponse.fromJson({
      'lineNo': 1,
      'raw': 'original',
      'status': 'NEEDS_REVIEW',
      'resolution': 'PENDING',
      ...json,
    });
    Map<String, Object?> issue(String code, bool acceptable) => {'code': code, 'acceptable': acceptable};

    test('ocorrência impeditiva ou linha longa corrigida não podem ser aceitas', () {
      expect(
        canAcceptAsIs(
          line({
            'issues': [issue('INVALID_CEP', true)],
          }),
        ),
        isTrue,
      );
      expect(
        canAcceptAsIs(
          line({
            'issues': [issue('INVALID_CEP', true), issue('DUPLICATE_PARCEL', false)],
          }),
        ),
        isFalse,
      );
      expect(canAcceptAsIs(line({'issues': <Object?>[]})), isFalse);
      expect(
        canAcceptAsIs(
          line({
            'issues': [issue('INVALID_CEP', true)],
            'rawTruncated': true,
            'resolution': 'FIXED',
          }),
        ),
        isFalse,
      );
    });

    test('linha corrigida e depois aceita mantém a correção no rascunho', () {
      final text = lineText(
        line({
          'resolution': 'ACCEPTED',
          'fields': {'street': 'Rua Nova', 'number': '5'},
        }),
      );
      expect(text, contains('Rua Nova'));
      expect(text, isNot(contains('original')));
    });
  });

  group('busca', () {
    test('acentos, caixa, número por começo de palavra e texto sem rua', () {
      LineResponse at(String? street, String? number, [String raw = '']) => LineResponse.fromJson({
        'lineNo': 1,
        'raw': raw,
        'fields': {'street': street, 'number': number},
      });
      final line = at('Avenida São João', '1045');
      for (final q in ['sao joao', 'SÃO', 'joão 10', '1045', '']) {
        expect(matchesSearch(line, q), isTrue, reason: q);
      }
      for (final q in ['45', 'joana', 'joao 2']) {
        expect(matchesSearch(line, q), isFalse, reason: q);
      }
      expect(matchesSearch(at(null, null, 'Praça da Sé'), 'se'), isTrue);
    });

    testWidgets('500 linhas: filtra sem mudar o lote, mostra o grupo inteiro e volta à posição', (tester) async {
      backend.groupsNeedConfirmation = true;
      final text = [for (var i = 1; i <= 499; i++) 'Rua Ágata, $i', 'Rua Ágata, 250'].join('\n');
      await review(tester, text);
      final before = state(tester).batch;
      final list = find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first;
      final position = tester.state<ScrollableState>(list).position..jumpTo(9000);
      await tester.pumpAndSettle();
      final watch = Stopwatch()..start();
      await tester.tap(find.byTooltip('Buscar rua ou número'));
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue, reason: 'campo já em foco');
      await tester.enterText(find.byType(TextField), 'agata 250');
      await tester.pumpAndSettle();
      debugPrint('busca em 500 linhas: ${watch.elapsedMilliseconds} ms');
      expect(find.text('2 encomendas de 500'), findsOneWidget);
      expect(find.text('Rua Ágata, 250'), findsNWidgets(3), reason: 'o grupo e as duas linhas');
      expect(identical(state(tester).batch, before), isTrue);

      await tapOn(tester, groupTile('250, 500'));
      expect(find.text('Confirmar mesma parada'), findsOneWidget);
      Navigator.of(tester.element(find.text('Confirmar mesma parada'))).pop();
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'rua que não existe');
      await tester.pumpAndSettle();
      expect(find.textContaining('Nenhuma encomenda ativa'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing, reason: 'voltar fecha só a busca');
      expect(find.text('Conferir endereços'), findsOneWidget);
      expect(position.pixels, 9000);
      expect(puts(), isEmpty);
    });

    testWidgets('filtro que esconde parte do grupo: o painel mostra todas as afetadas', (tester) async {
      backend.groupsNeedConfirmation = true;
      await review(tester, two);
      final batch = state(tester).batch!;
      expect(groupLines(batch, pendingGroups(batch).single), hasLength(2));
      await tester.tap(find.byTooltip('Buscar rua ou número'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'rua');
      await tester.pumpAndSettle();
      await tapOn(tester, groupTile('1, 2'));
      expect(find.textContaining('Linha 1'), findsWidgets);
      expect(
        find.descendant(of: find.byType(GroupReviewSheet), matching: find.textContaining('Linha ')),
        findsNWidgets(2),
      );
    });
  });

  for (final brightness in Brightness.values) {
    for (final width in [320.0, 430.0]) {
      testWidgets('acessível: $width pt, ${brightness.name}, texto 200%, movimento reduzido', (tester) async {
        final semantics = tester.ensureSemantics();
        tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
          disableAnimations: true,
        );
        backend
          ..groupsNeedConfirmation = true
          ..finalGeo = ((no) => no == 3 ? 'AMBIGUOUS' : 'LOCATED')
          ..candidates = {
            3: [
              memory,
              candidate(1, 'RUA MARECHAL DE NOME COMPRIDO', number: 7, reasons: ['CEP_MISMATCH']),
            ],
          };
        await review(
          tester,
          '$two\nRua Marechal de Nome Comprido, 7',
          size: Size(width, 720),
          textScale: 2,
          brightness: brightness,
        );
        Future<void> check() async {
          expect(tester.takeException(), isNull);
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
        }

        await check();
        await tester.tap(find.byTooltip('Buscar rua ou número'));
        await tester.pump();
        await tester.pump();
        await check();
        await tester.tap(find.byTooltip('Fechar busca'));
        await tester.pump();
        await tester.pump();
        await reveal(tester, groupTile('1, 2'));
        await tester.tap(groupTile('1, 2'));
        await tester.pump();
        await tester.pump();
        expect(find.byType(GroupReviewSheet), findsOneWidget, reason: 'sem animação de entrada');
        expect(find.bySemanticsLabel('Separar a encomenda da linha 2'), findsOneWidget);
        await check();
        Navigator.of(tester.element(find.byType(GroupReviewSheet))).pop();
        await tester.pumpAndSettle();
        await reveal(tester, find.text('Rua Marechal de Nome Comprido, 7'));
        await tester.tap(find.text('Rua Marechal de Nome Comprido, 7'));
        await tester.pump();
        await tester.pump();
        await check();
        semantics.dispose();
      });
    }
  }
}
