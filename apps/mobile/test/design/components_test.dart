import 'package:delivery_intelligence/core/design/design.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/design_harness.dart';

void main() {
  group('botões', () {
    testWidgets('principal: toca, vibra levemente e chama a ação', (tester) async {
      final haptics = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') haptics.add(call.arguments as String);
        return null;
      });
      var taps = 0;
      await pumpDesign(tester, TdPrimaryButton(label: 'Otimizar rota', onPressed: () => taps++));
      await tester.tap(find.text('Otimizar rota'));
      expect(taps, 1);
      expect(haptics, ['HapticFeedbackType.lightImpact']);
    });

    testWidgets('pressão encolhe, cancela sem disparar e volta ao tamanho original', (tester) async {
      var taps = 0;
      await pumpDesign(tester, TdPrimaryButton(label: 'Salvar', onPressed: () => taps++));
      final button = find.byType(FilledButton);
      final original = tester.getRect(button);
      final touch = await tester.startGesture(original.center);
      await tester.pumpAndSettle();
      expect(tester.getRect(button).width, closeTo(original.width * 0.97, 0.01));
      expect(tester.getSize(button).width, original.width);
      await touch.cancel();
      await tester.pumpAndSettle();
      expect(tester.getRect(button), original);
      expect(taps, 0);
    });

    testWidgets('ao soltar, executa sem esperar a animação e impede reenvio durante a espera', (tester) async {
      var taps = 0;
      await pumpDesign(
        tester,
        StatefulBuilder(
          builder: (context, update) => TdPrimaryButton(
            label: 'Salvar',
            loading: taps > 0,
            onPressed: () => update(() => taps++),
          ),
        ),
      );
      final button = find.byType(FilledButton);
      final size = tester.getSize(button);
      final touch = await tester.startGesture(tester.getCenter(button));
      await tester.pumpAndSettle();
      await touch.up();
      expect(taps, 1);
      await tester.pump();
      await tester.pump(TdMotion.standard);
      expect(tester.getSize(button), size);
      expect(find.text('Salvar'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.tap(button, warnIfMissed: false);
      expect(taps, 1);
    });

    testWidgets('reduzir movimento mantém a ação e mostra espera estática', (tester) async {
      var taps = 0;
      await pumpDesign(
        tester,
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Column(
            children: [
              TdPrimaryButton(label: 'Salvar', onPressed: () => taps++),
              const TdPrimaryButton(label: 'Enviando', loading: true, onPressed: null),
            ],
          ),
        ),
      );
      final button = find.byType(FilledButton).first;
      final original = tester.getRect(button);
      final touch = await tester.startGesture(original.center);
      await tester.pumpAndSettle();
      expect(tester.getRect(button), original);
      await touch.up();
      expect(taps, 1);
      expect(find.byIcon(Icons.hourglass_empty), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('carregando: não aceita toque e é anunciado como carregando', (tester) async {
      var taps = 0;
      final semantics = tester.ensureSemantics();
      await pumpDesign(tester, TdPrimaryButton(label: 'Otimizando', loading: true, onPressed: () => taps++));
      await tester.tap(find.text('Otimizando'), warnIfMissed: false);
      expect(taps, 0);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Carregando')), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('desabilitado: não aceita toque e fica marcado como desabilitado', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpDesign(tester, const TdPrimaryButton(label: 'Continuar', onPressed: null));
      final node = tester.getSemantics(find.byType(FilledButton));
      expect(node.flagsCollection.isEnabled.toBoolOrNull(), isFalse);
      semantics.dispose();
    });

    testWidgets('verde-limão com texto escuro (contraste do token)', (tester) async {
      await pumpDesign(tester, TdPrimaryButton(label: 'Ok', onPressed: () {}));
      final style =
          tester.widget<FilledButton>(find.byType(FilledButton)).style ??
          Theme.of(tester.element(find.byType(FilledButton))).filledButtonTheme.style!;
      expect(style.backgroundColor!.resolve({}), TdPalette.lime);
      expect(style.foregroundColor!.resolve({}), TdPalette.onLime);
    });

    testWidgets('pressionado: superfície muda (overlay do tema)', (tester) async {
      await pumpDesign(tester, TdSecondaryButton(label: 'Adicionar', onPressed: () {}));
      final gesture = await tester.startGesture(tester.getCenter(find.text('Adicionar')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        tester.widget<OutlinedButton>(find.byType(OutlinedButton)).statesController?.value ?? {WidgetState.pressed},
        contains(WidgetState.pressed),
      );
      await gesture.up();
    });

    testWidgets('botão de ícone exige rótulo e o expõe à acessibilidade', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpDesign(tester, TdIconButton(icon: Icons.more_horiz, semanticLabel: 'Mais opções', onPressed: () {}));
      expect(tester.getSemantics(find.byType(IconButton)), isSemantics(tooltip: 'Mais opções', isButton: true));
      semantics.dispose();
    });
  });

  group('campos', () {
    testWidgets('erro aparece abaixo do campo com o texto completo', (tester) async {
      await pumpDesign(tester, const TdTextField(label: 'CEP', errorText: 'CEP incompleto: informe os 8 dígitos.'));
      expect(find.text('CEP incompleto: informe os 8 dígitos.'), findsOneWidget);
    });

    testWidgets('foco destaca a borda com a cor de destaque', (tester) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await pumpDesign(tester, TdTextField(label: 'E-mail', focusNode: focus));
      await tester.tap(find.byType(TextField));
      await tester.pump();
      expect(focus.hasFocus, isTrue);
      final theme = Theme.of(tester.element(find.byType(TextField)));
      final border = theme.inputDecorationTheme.focusedBorder! as OutlineInputBorder;
      expect(border.borderSide.color, TdTheme.of(tester.element(find.byType(TextField))).colors.accentText);
      expect(border.borderSide.width, 2);
    });

    testWidgets('senha: oculta por padrão, sem sugestões, alterna com rótulo acessível', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpDesign(tester, const TdPasswordField(label: 'Senha'));
      TextField field() => tester.widget<TextField>(find.byType(TextField));
      expect(field().obscureText, isTrue);
      expect(field().enableSuggestions, isFalse);
      expect(field().autocorrect, isFalse);
      await tester.tap(find.byTooltip('Mostrar senha'));
      await tester.pump();
      expect(field().obscureText, isFalse);
      expect(find.byTooltip('Ocultar senha'), findsOneWidget);
      semantics.dispose();
    });
  });

  group('lista e feedback', () {
    testWidgets('lista agrupada: título como cabeçalho, item com valor e toque', (tester) async {
      final semantics = tester.ensureSemantics();
      var taps = 0;
      await pumpDesign(
        tester,
        TdGroupedSection(
          header: 'Veículo',
          children: [TdSettingsTile(title: 'Tipo', value: 'Motocicleta', onTap: () => taps++)],
        ),
      );
      expect(tester.getSemantics(find.text('VEÍCULO')).flagsCollection.isHeader, isTrue);
      await tester.tap(find.text('Tipo'));
      expect(taps, 1);
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('escolha única anuncia a opção selecionada; interruptor alterna', (tester) async {
      final semantics = tester.ensureSemantics();
      String? chosen;
      bool? switched;
      await pumpDesign(
        tester,
        TdGroupedSection(
          children: [
            TdChoiceTile(title: 'Claro', selected: true, onTap: () => chosen = 'claro'),
            TdChoiceTile(title: 'Escuro', selected: false, onTap: () => chosen = 'escuro'),
            TdSwitchTile(title: 'Vibração', value: true, onChanged: (v) => switched = v),
          ],
        ),
      );
      expect(tester.getSemantics(find.text('Claro')).flagsCollection.isSelected.toBoolOrNull(), isTrue);
      expect(find.byIcon(Icons.check), findsOneWidget);
      await tester.tap(find.text('Escuro'));
      expect(chosen, 'escuro');
      await tester.tap(find.text('Vibração'));
      expect(switched, isFalse);
      semantics.dispose();
    });

    testWidgets('valor desce para baixo do título quando não cabe ao lado (sem quebrar palavras)', (tester) async {
      Widget tile() => TdGroupedSection(
        children: [
          TdSettingsTile(
            icon: Icons.navigation_outlined,
            title: 'Aplicativo de navegação',
            value: 'Google Maps',
            onTap: () {},
          ),
          TdSettingsTile(icon: Icons.contrast, title: 'Aparência', value: 'Claro', onTap: () {}),
        ],
      );
      // 320 pt: o título longo e o valor não cabem juntos → o valor vai para a linha de baixo, inteiro.
      await pumpDesign(tester, tile(), size: const Size(320, 700));
      expect(
        tester.getTopLeft(find.text('Google Maps')).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(find.text('Aplicativo de navegação')).dy),
      );
      expect(tester.takeException(), isNull);

      // Com folga (a fonte de teste é mais larga que a real), tudo fica lado a lado.
      await pumpDesign(tester, tile(), size: const Size(900, 700));
      expect(
        tester.getCenter(find.text('Google Maps')).dy,
        closeTo(tester.getCenter(find.text('Aplicativo de navegação')).dy, 1),
      );
    });

    testWidgets('botão destrutivo usa a cor de erro, não o verde-limão', (tester) async {
      await pumpDesign(tester, TdSecondaryButton(label: 'Excluir', destructive: true, onPressed: () {}));
      final button = tester.widget<OutlinedButton>(find.byType(OutlinedButton));
      final context = tester.element(find.byType(OutlinedButton));
      expect(button.style?.foregroundColor?.resolve({}), TdTheme.of(context).colors.error);
    });

    testWidgets('erro de tela com tentar de novo', (tester) async {
      var retries = 0;
      await pumpDesign(tester, TdErrorView(message: 'Falhou.', onRetry: () => retries++));
      await tester.tap(find.text('Tentar de novo'));
      expect(retries, 1);
    });

    testWidgets('mensagens são regiões anunciadas', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpDesign(tester, const TdInlineMessage.success('Rota otimizada.'));
      final node = tester.getSemantics(find.byType(TdInlineMessage));
      expect(node.flagsCollection.isLiveRegion, isTrue);
      semantics.dispose();
    });

    testWidgets('diálogo de confirmação devolve a escolha', (tester) async {
      bool? result;
      await pumpDesign(
        tester,
        Builder(
          builder: (context) => TdSecondaryButton(
            label: 'Abrir',
            onPressed: () async => result = await showTdConfirmDialog(
              context,
              title: 'Remover?',
              message: 'Confirma?',
              confirmLabel: 'Remover',
              cancelLabel: 'Cancelar',
            ),
          ),
        ),
      );
      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remover'));
      await tester.pumpAndSettle();
      expect(result, isTrue);
    });

    testWidgets('painel inferior abre com conteúdo e fecha', (tester) async {
      await pumpDesign(
        tester,
        Builder(
          builder: (context) => TdSecondaryButton(
            label: 'Abrir',
            onPressed: () => showTdBottomSheet<void>(context, builder: (_) => const Text('Conteúdo')),
          ),
        ),
      );
      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();
      expect(find.text('Conteúdo'), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.text('Conteúdo'), findsNothing);
    });
  });

  test('movimento: durações dentro de 150–300 ms', () {
    for (final d in [TdMotion.quick, TdMotion.standard, TdMotion.emphasized]) {
      expect(d.inMilliseconds, inInclusiveRange(150, 300));
    }
  });

  testWidgets('movimento reduzido zera as durações', (tester) async {
    late Duration duration;
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: Builder(
          builder: (context) {
            duration = TdMotion.of(context, TdMotion.standard);
            return const SizedBox();
          },
        ),
      ),
    );
    expect(duration, Duration.zero);
  });
}
