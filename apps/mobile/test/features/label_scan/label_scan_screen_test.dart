import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:delivery_intelligence/core/session/token_store.dart';
import 'package:delivery_intelligence/features/address_entry/application/address_entry_controller.dart';
import 'package:delivery_intelligence/features/label_scan/data/label_scan_device.dart';
import 'package:delivery_intelligence/features/routes/application/home_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/app_harness.dart';
import '../../support/fake_adapter.dart';
import '../../support/fake_delivery_backend.dart';

/// Câmera falsa: nenhuma permissão real; cada abertura e fechamento fica registrado.
class FakeCamera implements LabelCamera {
  FakeCamera(this.owner);

  final FakeCameras owner;
  bool closed = false;

  @override
  Future<void> open() async {
    owner.opened++;
    owner.log.add('open');
    await owner.gate?.future;
    final issue = owner.issue;
    if (issue != null) {
      throw LabelCameraFailure(issue);
    }
  }

  @override
  Widget preview() => const ColoredBox(color: Color(0xFF202020), child: SizedBox.expand());

  @override
  Future<String> capture() async {
    await owner.captureGate?.future;
    if (owner.captureFails) {
      throw const LabelCameraFailure(CameraIssue.unavailable);
    }
    final file = File('${owner.dir.path}/CAP_${owner.captures.length}.jpg')..writeAsBytesSync([0xFF, 0xD8]);
    owner.captures.add(file.path);
    return file.path;
  }

  @override
  Future<void> close() async {
    if (!closed) {
      closed = true;
      await owner.closeGate?.future;
      owner.closed++;
      owner.log.add('close');
    }
  }
}

class FakeCameras {
  FakeCameras(this.dir);

  final Directory dir;
  CameraIssue? issue;

  /// Segura a abertura, como o diálogo de permissão do sistema.
  Completer<void>? gate;

  /// Segura a foto (`takePicture` ainda sem resposta) e a liberação da câmera.
  Completer<void>? captureGate;
  Completer<void>? closeGate;
  bool captureFails = false;
  final log = <String>[];
  int opened = 0;
  int closed = 0;
  final captures = <String>[];
}

/// OCR falso: devolve as linhas de uma etiqueta sintética, ou espera até ser liberado.
class FakeOcr implements LabelOcr {
  List<String> lines = const [];
  bool fail = false;
  Completer<void>? gate;
  int purged = 0;
  int settingsOpened = 0;
  final seen = <String>[];

  @override
  Future<List<String>> recognize(String imagePath) async {
    seen.add(imagePath);
    await gate?.future;
    if (fail) {
      throw const LabelOcrFailure();
    }
    return lines;
  }

  @override
  Future<void> purgeCaptures() async => purged++;

  @override
  Future<void> openSettings() async => settingsOpened++;
}

const _label = [
  'REMETENTE',
  'Loja Sintética Ltda',
  'Av. Industrial, 500',
  'Campinas - SP',
  'CEP 13050-000',
  'DESTINATÁRIO',
  'Fulano de Teste',
  'CPF: 123.456.789-09',
  'Rua das Flores, 123, Apto 45',
  'Jardim Exemplo',
  'São Paulo - SP',
  'CEP: 01310-100',
  'Tel: (11) 98765-4321',
];

void main() {
  late FakeDeliveryBackend backend;
  late FakeCameras cameras;
  late FakeOcr ocr;
  late Directory dir;
  late InMemoryTokenStore store;

  setUp(() {
    backend = FakeDeliveryBackend();
    dir = Directory.systemTemp.createTempSync('label_scan_test');
    cameras = FakeCameras(dir);
    ocr = FakeOcr()..lines = _label;
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<FakeAdapter> pumpHome(WidgetTester tester, {double textScale = 1, Brightness brightness = Brightness.light}) =>
      pumpApp(
        tester,
        store: store = InMemoryTokenStore(testTokens),
        textScale: textScale,
        brightness: brightness,
        overrides: [
          clockProvider.overrideWithValue(() => DateTime(2026, 12, 17, 10)),
          labelOcrProvider.overrideWithValue(ocr),
          labelCameraFactoryProvider.overrideWithValue(() => FakeCamera(cameras)),
        ],
        server: backend.handle,
      );

  AddressEntryState entry(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(Scaffold).first)).read(addressEntryProvider);

  Future<void> reveal(WidgetTester tester, String text) async {
    if (find.text(text).evaluate().isEmpty) {
      tester.state<ScrollableState>(find.byType(Scrollable).last).position.jumpTo(0);
      await tester.pump();
    }
    if (find.text(text).evaluate().isEmpty) {
      await tester.scrollUntilVisible(find.text(text), 200, scrollable: find.byType(Scrollable).last);
    }
    await tester.ensureVisible(find.text(text).last);
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await reveal(tester, text);
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  Future<void> openScanner(WidgetTester tester) => tap(tester, 'Ler etiqueta');

  Future<bool> enabled(WidgetTester tester, String label) async {
    await reveal(tester, label);
    final button = find.ancestor(
      of: find.text(label).last,
      matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
    );
    return tester.widget<ButtonStyleButton>(button.first).onPressed != null;
  }

  testWidgets('câmera só depois do toque; lê, confere e adiciona ao rascunho sem enviar nada', (tester) async {
    final server = await pumpHome(tester);
    expect(cameras.opened, 0, reason: 'nenhuma câmera antes da ação');
    await openScanner(tester);
    expect(cameras.opened, 1);
    expect(
      ocr.purged,
      2,
      reason: 'ao iniciar o app e ao abrir a leitura: resíduos de leituras interrompidas são apagados',
    );
    await tap(tester, 'Ler');

    expect(find.text('Rua das Flores'), findsOneWidget);
    expect(find.text('123'), findsOneWidget);
    expect(find.text('Apto 45'), findsOneWidget);
    expect(find.text('01310100'), findsOneWidget);
    expect(find.textContaining('Fulano'), findsNothing);
    expect(find.textContaining('98765'), findsNothing);
    expect(cameras.closed, 1, reason: 'a câmera é liberada depois da foto');
    expect(File(cameras.captures.single).existsSync(), isFalse, reason: 'a foto é apagada depois da leitura');

    await reveal(tester, 'Adicionar à lista');
    await tester.tap(find.text('Adicionar à lista'));
    await tester.tap(find.text('Adicionar à lista'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(entry(tester).text.split('\n'), hasLength(1), reason: 'toque repetido não duplica');
    expect(entry(tester).text, contains('Logradouro: Rua das Flores | Número: 123 | Complemento: Apto 45'));
    expect(
      server.requests.where((r) => r.path.startsWith('/api/v1/imports')),
      isEmpty,
      reason: 'nada sai antes de Verificar',
    );
    await reveal(tester, 'Verificar endereços');
    expect(find.text('Verificar endereços'), findsOneWidget);
  });

  testWidgets('dois endereços sem marcação: exige escolher antes de adicionar', (tester) async {
    ocr.lines = ['Rua A, 10', 'Centro', 'Campinas - SP 13010-000', 'Rua B, 20', 'Centro', 'Campinas - SP 13010-001'];
    await pumpHome(tester);
    await openScanner(tester);
    await tap(tester, 'Ler');
    expect(find.text('A etiqueta tem mais de um endereço. Qual é o de entrega?'), findsOneWidget);
    expect(find.text('Adicionar à lista'), findsNothing);
    await tap(tester, 'Rua B, 20 · Campinas - SP');
    expect(await enabled(tester, 'Adicionar à lista'), isTrue);
    await tap(tester, 'Adicionar à lista');
    expect(entry(tester).text, contains('Rua B'));
  });

  testWidgets('dúvidas aparecem; sem número não adiciona; Editar abre o formulário preenchido', (tester) async {
    ocr.lines = ['Para: Teste', 'Rua Sem Numero', 'Bairro: Centro', 'Campinas - SP', 'CEP: 1301'];
    await pumpHome(tester);
    await openScanner(tester);
    await tap(tester, 'Ler');
    expect(find.text('Número não encontrado: confira na etiqueta e complete em Editar.'), findsOneWidget);
    expect(find.text('CEP incompleto na leitura: complete em Editar.'), findsOneWidget);
    expect(await enabled(tester, 'Adicionar à lista'), isFalse);
    await tap(tester, 'Editar');
    expect(find.text('Rua Sem Numero'), findsOneWidget, reason: 'formulário da 3.2.1 com os campos lidos');
    expect(find.text('Campinas'), findsOneWidget);
    expect(cameras.closed, cameras.opened, reason: 'câmera liberada ao sair');
  });

  testWidgets('ilegível e falha do OCR: Ler novamente reabre a câmera; digitação continua disponível', (tester) async {
    ocr.lines = ['%%%', 'Fragil'];
    await pumpHome(tester);
    await openScanner(tester);
    await tap(tester, 'Ler');
    expect(find.textContaining('Não deu para ler um endereço nesta foto'), findsOneWidget);
    await tap(tester, 'Ler novamente');
    expect(cameras.opened, 2);
    ocr.fail = true;
    await tap(tester, 'Ler');
    expect(find.text('A leitura falhou. Tente de novo ou digite o endereço.'), findsOneWidget);
    expect(cameras.captures.every((p) => !File(p).existsSync()), isTrue, reason: 'fotos apagadas também na falha');
    await tap(tester, 'Digitar endereço');
    expect(find.text('Logradouro'), findsWidgets);
  });

  for (final (issue, settings) in [
    (CameraIssue.denied, true),
    (CameraIssue.deniedPermanently, true),
    (CameraIssue.restricted, false),
    (CameraIssue.unavailable, false),
  ]) {
    testWidgets('câmera ${issue.name}: mensagem, alternativa manual e rascunho preservado', (tester) async {
      cameras.issue = issue;
      await pumpHome(tester);
      ProviderScope.containerOf(tester.element(find.byType(Scaffold).first))
          .read(addressEntryProvider.notifier)
          .setText('Rua Rascunho, 1');
      await openScanner(tester);
      expect(find.text('Digitar endereço'), findsOneWidget);
      expect(find.text('Abrir ajustes'), settings ? findsOneWidget : findsNothing);
      if (settings) {
        await tap(tester, 'Abrir ajustes');
        expect(ocr.settingsOpened, 1);
      }
      await tap(tester, 'Digitar endereço');
      expect(entry(tester).text, 'Rua Rascunho, 1');
    });
  }

  testWidgets('sair durante a leitura: resultado atrasado descartado e foto apagada', (tester) async {
    ocr.gate = Completer<void>();
    await pumpHome(tester);
    await openScanner(tester);
    await tester.tap(find.text('Ler'));
    await tester.pump();
    expect(find.text('Lendo a etiqueta…'), findsOneWidget);
    await tester.binding.handlePopRoute(); // voltar do sistema
    await tester.pumpAndSettle();
    ocr.gate!.complete();
    await tester.pumpAndSettle();
    expect(entry(tester).hasDraft, isFalse);
    expect(File(cameras.captures.single).existsSync(), isFalse);
    expect(cameras.closed, cameras.opened);
  });

  testWidgets('troca de conta durante a leitura: nada da leitura anterior aparece', (tester) async {
    ocr.gate = Completer<void>();
    await pumpHome(tester);
    await openScanner(tester);
    await tester.tap(find.text('Ler'));
    await tester.pump();
    await store.start(const SessionTokens(accessToken: 'b', refreshToken: 'rb'));
    await tester.pumpAndSettle();
    ocr.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Rua das Flores'), findsNothing);
    expect(entry(tester).hasDraft, isFalse);
  });

  testWidgets('app em segundo plano libera a câmera; ao voltar, abre de novo', (tester) async {
    await pumpHome(tester);
    await openScanner(tester);
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pump();
    expect(cameras.closed, 1);
    for (final s in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pumpAndSettle();
    expect(cameras.opened, 2);
    expect(find.text('Ler'), findsOneWidget);
  });

  for (final (scale, brightness) in [(1.0, Brightness.dark), (2.0, Brightness.light)]) {
    testWidgets('resultado sem overflow (texto ${scale}x, $brightness)', (tester) async {
      await pumpHome(tester, textScale: scale, brightness: brightness);
      ocr.gate = Completer<void>();
      await openScanner(tester);
      expect(tester.takeException(), isNull, reason: 'prévia');
      await reveal(tester, 'Ler');
      await tester.tap(find.text('Ler'));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'lendo');
      ocr.gate!.complete();
      await tester.pumpAndSettle();
      await reveal(tester, 'Adicionar à lista');
      expect(tester.takeException(), isNull);
    });
  }

  for (final issue in [CameraIssue.denied, null]) {
    testWidgets('diálogo de permissão (${issue?.name ?? 'aceita'}): pede uma vez só', (tester) async {
      await pumpHome(tester);
      final gate = cameras.gate = Completer<void>();
      cameras.issue = issue;
      await reveal(tester, 'Ler etiqueta');
      await tester.tap(find.text('Ler etiqueta').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive); // o diálogo do sistema aparece
      await tester.pump();
      gate.complete();
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(cameras.opened, 1);
      expect(find.text(issue == null ? 'Ler' : 'Abrir ajustes'), findsOneWidget);
    });
  }

  testWidgets('destinatário ilegível: avisa, não sugere o remetente e oferece digitar', (tester) async {
    ocr.lines = ['Av. Industrial, 500', 'Campinas - SP', '13050-000', 'DESTINATÁRIO', '%%% 123'];
    await pumpHome(tester);
    await openScanner(tester);
    await tap(tester, 'Ler');
    expect(find.textContaining('Não deu para ler o endereço do destinatário'), findsOneWidget);
    expect(find.text('Adicionar à lista'), findsNothing);
    await reveal(tester, 'Digitar endereço');
  });

  testWidgets('Adicionar bloqueado sempre diz o que fazer', (tester) async {
    ocr.lines = ['DESTINATÁRIO', 'Rua das Flores', 'Campinas - SP'];
    await pumpHome(tester);
    await openScanner(tester);
    await tap(tester, 'Ler');
    expect(await enabled(tester, 'Adicionar à lista'), isFalse);
    expect(find.text('Falta completar o endereço. Toque em Editar.'), findsOneWidget);
  });

  testWidgets('foto esquecida é apagada ao iniciar o app, sem abrir a câmera', (tester) async {
    await pumpHome(tester);
    expect(ocr.purged, 1);
    expect(cameras.opened, 0);
  });

  testWidgets('CTO 012-R1: trecho não identificado exige decisão; nada pessoal no corpo de POST /imports', (
    tester,
  ) async {
    ocr.lines = [
      'DESTINATARIO', 'Nome: Maria Sintetica', 'CPF 000.000.000-00', //
      'Rua Exemplo, 45, apto 8, Tel: (00) 90000-0000 maria@exemplo.test', 'Obs: chamar Maria no portao',
      'Maria Sintetica', 'Pinheiros', 'Cidade Teste - SP', '01310-100',
    ];
    final server = await pumpHome(tester);
    await openScanner(tester);
    await tap(tester, 'Ler');
    expect(await enabled(tester, 'Adicionar à lista'), isFalse, reason: 'dois trechos sem decisão');

    Future<void> decide(String part, String use) async {
      await reveal(tester, 'O que é “$part”?');
      final section = find.byKey(ValueKey('uncertain-$part'));
      final option = find.descendant(of: section, matching: find.text(use));
      await tester.ensureVisible(option);
      await tester.tap(option);
      await tester.pumpAndSettle();
    }

    await decide('Maria Sintetica', 'Não usar');
    expect(await enabled(tester, 'Adicionar à lista'), isFalse);
    await decide('Pinheiros', 'Bairro');
    await tap(tester, 'Adicionar à lista');
    expect(server.requests.where((r) => r.path.startsWith('/api/v1/imports')), isEmpty);
    await tap(tester, 'Verificar endereços');

    final post = server.requests.singleWhere((r) => r.method == 'POST' && r.path == '/api/v1/imports');
    final body = post.data is String ? jsonDecode(post.data as String) : jsonDecode(jsonEncode(post.data));
    expect(body, {
      'source': 'PASTE',
      'text':
          'Logradouro: Rua Exemplo | Número: 45 | Complemento: apto 8 | Bairro: Pinheiros | Cidade: Cidade Teste | '
          'UF: SP | CEP: 01310100',
    });
    for (final r in server.requests) {
      final sent = '${r.uri} ${r.data}';
      for (final personal in ['Maria', '000.000', '90000', '@', 'portao', 'CAP_']) {
        expect(sent, isNot(contains(personal)));
      }
    }
  });

  group('CTO 013-A: nome no complemento rotulado', () {
    const lines = [
      'DESTINATARIO', 'Rua Exemplo, 45', 'Complemento: apto 8 Maria Sintetica', 'Bairro: Pinheiros', //
      'Cidade Teste - SP', '01310-100',
    ];

    testWidgets('pergunta antes de adicionar; "Não usar" tira o nome do POST /imports', (tester) async {
      ocr.lines = lines;
      final server = await pumpHome(tester);
      await openScanner(tester);
      await tap(tester, 'Ler');
      expect(await enabled(tester, 'Adicionar à lista'), isFalse);
      await tap(tester, 'Não usar');
      await tap(tester, 'Adicionar à lista');
      expect(server.requests.where((r) => r.path.startsWith('/api/v1/imports')), isEmpty);
      await tap(tester, 'Verificar endereços');
      final post = server.requests.singleWhere((r) => r.method == 'POST' && r.path == '/api/v1/imports');
      expect(jsonDecode(post.data is String ? post.data as String : jsonEncode(post.data)), {
        'source': 'PASTE',
        'text':
            'Logradouro: Rua Exemplo | Número: 45 | Complemento: apto 8 | Bairro: Pinheiros | Cidade: Cidade Teste | '
            'UF: SP | CEP: 01310100',
      });
      expect(server.requests.where((r) => '${r.uri} ${r.data}'.contains('Maria')), isEmpty);
    });

    testWidgets('Editar sem decidir abre o formulário sem o trecho incerto', (tester) async {
      ocr.lines = lines;
      await pumpHome(tester);
      await openScanner(tester);
      await tap(tester, 'Ler');
      await tap(tester, 'Editar');
      expect(find.text('apto 8'), findsOneWidget);
      expect(find.textContaining('Maria'), findsNothing);
    });
  });

  group('CTO 012-R1, item 3: ciclo de vida durante a foto e a leitura', () {
    void leave(WidgetTester tester) {
      for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
    }

    void comeBack(WidgetTester tester) {
      for (final s in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
    }

    /// Toca em "Ler" com a foto ainda sem resposta.
    Future<void> startCapture(WidgetTester tester) async {
      await pumpHome(tester);
      await openScanner(tester);
      cameras.captureGate = Completer<void>();
      await tester.tap(find.text('Ler'));
      await tester.pump();
    }

    /// A foto chega tarde: nada é lido e o arquivo é apagado.
    Future<void> lateCapture(WidgetTester tester) async {
      cameras.captureGate!.complete();
      await tester.idle();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(cameras.captures, hasLength(1));
      expect(File(cameras.captures.single).existsSync(), isFalse, reason: 'a foto não fica no aparelho');
      expect(ocr.seen, isEmpty);
      expect(tester.takeException(), isNull);
    }

    testWidgets('sair do app antes de a foto chegar libera a câmera, mesmo sem outro quadro', (tester) async {
      ocr.lines = _label;
      await startCapture(tester);
      leave(tester);
      await tester.idle(); // sem pump: suspenso, o app não desenha
      expect(cameras.closed, 1);
      await lateCapture(tester);
      comeBack(tester);
      await tester.pumpAndSettle();
      expect(cameras.opened, 2);
      expect(find.text('Ler'), findsOneWidget);
    });

    testWidgets('voltar rápido: a foto atrasada não fecha a câmera nova nem mostra resultado', (tester) async {
      ocr.lines = _label;
      await startCapture(tester);
      leave(tester);
      comeBack(tester);
      await tester.pumpAndSettle();
      expect(cameras.log, ['open', 'close', 'open'], reason: 'só abre depois de liberar a anterior');
      await lateCapture(tester);
      expect(cameras.closed, 1);
      expect(find.text('Rua das Flores'), findsNothing);
      cameras.captureGate = null;
      await tap(tester, 'Ler');
      expect(find.text('Rua das Flores'), findsOneWidget);
    });

    testWidgets('voltar rápido: a falha atrasada da foto não derruba a câmera nova', (tester) async {
      await startCapture(tester);
      leave(tester);
      comeBack(tester);
      await tester.pumpAndSettle();
      cameras.captureFails = true;
      cameras.captureGate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Ler'), findsOneWidget);
      expect(cameras.closed, 1);
    });

    testWidgets('fechar a tela antes de a foto chegar', (tester) async {
      await startCapture(tester);
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Ler'), findsNothing);
      await lateCapture(tester);
      expect(cameras.closed, 1);
      expect(cameras.opened, 1);
    });

    testWidgets('trocar de conta antes de a foto chegar', (tester) async {
      ocr.lines = _label;
      await startCapture(tester);
      await store.start(const SessionTokens(accessToken: 'b', refreshToken: 'rb'));
      await tester.pump();
      await lateCapture(tester);
      expect(cameras.closed, 1);
      expect(entry(tester).hasDraft, isFalse);
    });

    testWidgets('sair durante o reconhecimento: câmera já liberada, foto apagada e resultado na volta', (tester) async {
      ocr.lines = _label;
      await pumpHome(tester);
      await openScanner(tester);
      ocr.gate = Completer<void>();
      await tester.tap(find.text('Ler'));
      await tester.pump();
      await tester.pump();
      expect(ocr.seen, hasLength(1));
      leave(tester);
      await tester.idle();
      expect(cameras.closed, 1);
      ocr.gate!.complete();
      await tester.idle();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      expect(File(cameras.captures.single).existsSync(), isFalse);
      comeBack(tester);
      await tester.pumpAndSettle();
      expect(cameras.opened, 1);
      expect(find.text('Rua das Flores'), findsOneWidget);
    });

    testWidgets('foto pronta com o app já sem desenhar: libera a câmera e lê mesmo assim', (tester) async {
      ocr.lines = _label;
      await startCapture(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      cameras.captureGate!.complete();
      await tester.idle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await tester.idle();
      expect(cameras.closed, 1);
      expect(ocr.seen, hasLength(1));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
    });

    testWidgets('enquadrando: sair do app libera a câmera sem depender de outro quadro', (tester) async {
      await pumpHome(tester);
      await openScanner(tester);
      leave(tester);
      await tester.idle();
      expect(cameras.closed, 1);
      comeBack(tester);
      await tester.pumpAndSettle();
      expect(cameras.log, ['open', 'close', 'open']);
    });

    testWidgets('fechar a tela enquanto a câmera anterior ainda é liberada: não abre outra', (tester) async {
      await pumpHome(tester);
      await openScanner(tester);
      cameras.closeGate = Completer<void>();
      leave(tester);
      await tester.idle();
      comeBack(tester);
      await tester.pump();
      expect(cameras.opened, 1, reason: 'espera a anterior ser liberada');
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      cameras.closeGate!.complete();
      await tester.pumpAndSettle();
      expect(cameras.opened, 1);
      expect(tester.takeException(), isNull);
    });
  });
}
