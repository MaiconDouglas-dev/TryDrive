import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/design/design.dart';
import '../../../core/api/api_providers.dart';
import '../../../l10n/app_localizations.dart';
import '../../address_entry/application/address_entry_controller.dart';
import '../../address_entry/domain/address_input.dart';
import '../../address_entry/presentation/address_form_screen.dart' show ScanFormRequest;
import '../../address_entry/presentation/pending_review_notice.dart';
import '../application/scan_session.dart';
import '../data/label_scan_device.dart';
import '../domain/label_parser.dart';

/// Leitura de etiquetas com a câmera, uma por vez e com o veículo parado (ciclos 3.2.2 e 3.2.3).
///
/// "Adicionar e ler próxima" aceita uma encomenda na [ScanSession] e prepara a câmera; a foto seguinte só sai com outro
/// toque em "Ler". As leituras entram no rascunho juntas, em "Adicionar à lista" ou "Revisar lista".
///
/// A câmera só é pedida depois do toque em "Ler etiqueta". A foto é lida no aparelho e apagada em seguida; só os
/// campos de entrega ficam, e só vão para o rascunho quando a pessoa toca em "Adicionar à lista". Nada é enviado
/// ao servidor antes de "Verificar endereços", como na digitação e na colagem.
class LabelScanScreen extends ConsumerStatefulWidget {
  const LabelScanScreen({super.key});

  /// Tempos medidos: `preview` (abertura da câmera), `ocr` (leitura da foto), `result` (toque em "Ler" até o resultado)
  /// e `next` (inclusão até a prévia seguinte). Só para medição em teste.
  @visibleForTesting
  static void Function(String phase, Duration elapsed)? onTiming;

  @override
  ConsumerState<LabelScanScreen> createState() => _LabelScanScreenState();
}

/// O que a pessoa disse sobre um trecho não identificado da etiqueta.
enum _Use { district, complement, discard }

/// O que fazer com as leituras aceitas ao sair.
enum _Leave { stay, review, discard }

enum _Phase { opening, ready, reading, result, failure }

class _LabelScanScreenState extends ConsumerState<LabelScanScreen> with WidgetsBindingObserver {
  late final LabelOcr _ocr = ref.read(labelOcrProvider);
  LabelCamera? _camera;
  _Phase _phase = _Phase.opening;
  CameraIssue? _issue;
  bool _ocrFailed = false;

  /// Houve leitura: há memória do reconhecedor a devolver na saída.
  bool _recognized = false;
  LabelReading? _reading;
  int? _chosen;
  bool _added = false;

  /// A pessoa disse que o endereço repetido é de outra encomenda.
  bool _otherParcel = false;

  /// O rascunho tem uma pendência que a leitura apagaria: a câmera nem abre.
  late bool _gated = !ref.read(addressEntryProvider).acceptsScans;

  /// O formulário está por cima desta tela: a câmera fica fechada até voltar.
  bool _covered = false;

  /// Tempo desde a última inclusão, até a prévia seguinte.
  Stopwatch? _sinceAdded;

  /// Decisões sobre os trechos de [LabelAddress.uncertain] do endereço escolhido.
  final _uses = <String, _Use>{};

  /// Muda a cada abertura, leitura, saída ou troca de conta: resultados de uma etapa anterior são descartados.
  int _seq = 0;

  /// Liberação da câmera anterior em andamento: a próxima só abre depois dela.
  Future<void>? _closing;

  /// Espera do quadro sem a prévia; termina também se o app parar de desenhar (suspenso).
  Completer<void>? _frame;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!_gated) {
      _open();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _seq++;
    _stopWaitingFrame();
    _closeCamera();
    if (_recognized) {
      unawaited(_ocr.release());
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Libera a câmera ao sair do app; volta a abrir se a pessoa estava enquadrando. Durante a abertura, `inactive`
    // é o próprio diálogo de permissão: reagir a ele pediria a câmera de novo depois de uma recusa.
    // Na foto (`reading` com a câmera ainda aberta), sair do app cancela a leitura; no reconhecimento a câmera já foi
    // liberada e o resultado aparece na volta.
    final leaving =
        state == AppLifecycleState.paused || (state == AppLifecycleState.inactive && _phase == _Phase.ready);
    if (state != AppLifecycleState.resumed && state != AppLifecycleState.inactive) {
      _stopWaitingFrame();
    }
    if (leaving) {
      if (_phase == _Phase.opening || _phase == _Phase.ready || (_phase == _Phase.reading && _camera != null)) {
        _seq++;
        _releaseCamera(nextPhase: _Phase.opening);
      }
    } else if (state == AppLifecycleState.resumed && _phase == _Phase.opening && _camera == null) {
      if (!_gated && !_covered) {
        _open();
      }
    }
  }

  void _stopWaitingFrame() {
    final frame = _frame;
    _frame = null;
    frame?.complete();
  }

  Future<void> _closeCamera() {
    final camera = _camera;
    _camera = null;
    return _close(camera);
  }

  Future<void> _close(LabelCamera? camera, {Future<void>? after}) {
    if (camera == null) {
      return _closing ?? Future.value();
    }
    final previous = _closing;
    return _closing = () async {
      await previous;
      await after;
      try {
        await camera.close();
      } on Exception {
        // O plugin pode recusar a liberação no meio de uma foto: não impede abrir de novo.
      }
    }();
  }

  /// Tira a prévia da tela e só depois libera a câmera: o plugin não aceita desenhar uma câmera já liberada. Com o app
  /// suspenso nenhum quadro é desenhado: libera sem esperar.
  Future<void> _releaseCamera({required _Phase nextPhase}) {
    final camera = _camera;
    if (!mounted) {
      return _closeCamera();
    }
    setState(() {
      _camera = null;
      _phase = nextPhase;
    });
    Future<void>? drawn;
    if (WidgetsBinding.instance.framesEnabled) {
      final frame = _frame ??= Completer<void>();
      WidgetsBinding.instance.endOfFrame.then((_) {
        if (identical(_frame, frame)) {
          _stopWaitingFrame();
        }
      });
      drawn = frame.future;
    }
    return _close(camera, after: drawn);
  }

  Future<void> _open() async {
    final seq = ++_seq;
    if (_phase != _Phase.opening) {
      setState(() => _phase = _Phase.opening);
    }
    _issue = null;
    unawaited(_ocr.purgeCaptures());
    await _closeCamera();
    // Durante a espera a pessoa pode ter saído da tela, do app ou da conta.
    if (seq != _seq || !mounted) {
      return;
    }
    final camera = ref.read(labelCameraFactoryProvider)();
    _camera = camera;
    final watch = Stopwatch()..start();
    try {
      await camera.open();
    } on LabelCameraFailure catch (e) {
      if (seq == _seq && mounted) {
        _camera = null;
        setState(() {
          _phase = _Phase.failure;
          _issue = e.issue;
        });
      }
      await camera.close();
      return;
    }
    if (seq != _seq || !mounted) {
      await camera.close();
      return;
    }
    LabelScanScreen.onTiming?.call('preview', watch.elapsed);
    if (_sinceAdded case final since?) {
      LabelScanScreen.onTiming?.call('next', since.elapsed);
      _sinceAdded = null;
    }
    setState(() => _phase = _Phase.ready);
  }

  Future<void> _read() async {
    final camera = _camera;
    if (_phase != _Phase.ready || camera == null) {
      return;
    }
    final seq = ++_seq;
    final total = Stopwatch()..start();
    setState(() {
      _phase = _Phase.reading;
      _ocrFailed = false;
    });
    String? path;
    try {
      path = await camera.capture();
      // Foto atrasada (saiu da tela, do app ou da conta): só apaga o arquivo; a câmera atual pode ser outra.
      if (seq != _seq || !mounted) {
        return;
      }
      // A foto já foi tirada: a câmera é liberada enquanto lê.
      await _releaseCamera(nextPhase: _Phase.reading);
      if (seq != _seq || !mounted) {
        return;
      }
      final watch = Stopwatch()..start();
      _recognized = true;
      final lines = await _ocr.recognize(path);
      LabelScanScreen.onTiming?.call('ocr', watch.elapsed);
      if (seq != _seq || !mounted) {
        return;
      }
      _show(parseLabel(lines));
      LabelScanScreen.onTiming?.call('result', total.elapsed);
    } on LabelOcrFailure {
      if (seq == _seq && mounted) {
        setState(() {
          _reading = null;
          _ocrFailed = true;
          _phase = _Phase.result;
        });
      }
    } on LabelCameraFailure catch (e) {
      if (seq == _seq && mounted) {
        _issue = e.issue;
        await _releaseCamera(nextPhase: _Phase.failure);
      }
    } finally {
      if (path != null) {
        await deleteCapture(path);
      }
    }
  }

  void _show(LabelReading reading) {
    final recipient = reading.recipient;
    setState(() {
      _reading = reading;
      _chosen = recipient == null ? null : reading.addresses.indexOf(recipient);
      _phase = _Phase.result;
      _ocrFailed = false;
      _added = false;
      _otherParcel = false;
      _uses.clear();
    });
  }

  void _again() {
    setState(() {
      _reading = null;
      _chosen = null;
      _ocrFailed = false;
      // Solta a trava do toque duplo; fora de `result` nada é aceito.
      _added = false;
    });
    _open();
  }

  LabelAddress? get _selected {
    final reading = _reading;
    final chosen = _chosen;
    return reading == null || chosen == null ? null : reading.addresses[chosen];
  }

  /// Campos do endereço com as decisões da pessoa. Trecho sem decisão não entra.
  AddressInput _resolved(LabelAddress address) {
    var input = address.input;
    for (final text in address.uncertain) {
      input = switch (_uses[text]) {
        _Use.district => input.copyWith(district: text),
        _Use.complement => input.copyWith(complement: [input.complement, text].where((s) => s.isNotEmpty).join(', ')),
        _Use.discard || null => input,
      };
    }
    return input;
  }

  void _use(String text, _Use use) => setState(() {
    if (use == _Use.district) {
      _uses.removeWhere((_, other) => other == _Use.district);
    }
    _uses[text] = use;
  });

  int? get _maxStops => ref.read(maxStopsProvider).value;

  /// Aceita a encomenda na sessão, uma vez por leitura.
  bool _accept(AddressInput input) {
    if (_added || _phase != _Phase.result) {
      return false;
    }
    return _added = ref.read(scanSessionProvider.notifier).add(input, maxStops: _maxStops);
  }

  void _add(AddressInput input) {
    if (_accept(input)) {
      _review();
    }
  }

  /// Aceita e prepara a câmera. A próxima foto depende de um novo toque em "Ler".
  void _addAndNext(AddressInput input) {
    if (_accept(input)) {
      _sinceAdded = Stopwatch()..start();
      _again();
    }
  }

  /// Passa as leituras para o rascunho e abre a conferência. Foto ou resultado ainda não aceito fica de fora.
  void _review() {
    if (ref.read(scanSessionProvider.notifier).integrate()) {
      _seq++;
      context.pushReplacement(AppRoutes.entryReview);
    } else {
      // O rascunho não pode mudar agora: as leituras continuam na sessão e a tela diz o que resolver.
      _seq++;
      _releaseCamera(nextPhase: _Phase.opening);
      setState(() => _gated = true);
    }
  }

  /// Abre o formulário por cima; o endereço conferido volta como resultado desta leitura.
  Future<void> _openForm(AddressInput? initial) async {
    if (_added || _covered || _phase == _Phase.reading) {
      return;
    }
    _covered = true;
    _seq++;
    final generation = ref.read(sessionGenerationProvider);
    if (_camera != null || _phase == _Phase.opening) {
      unawaited(_releaseCamera(nextPhase: _Phase.opening));
    }
    final edited = await context.push<AddressInput>(AppRoutes.entryForm, extra: ScanFormRequest(initial));
    _covered = false;
    if (!mounted || generation != ref.read(sessionGenerationProvider)) {
      return;
    }
    if (edited != null) {
      _show(LabelReading([LabelAddress(input: edited, role: LabelRole.recipient, doubts: const {})]));
    } else if (_phase == _Phase.opening) {
      await _open();
    }
  }

  /// Sem leituras aceitas, digitar segue o fluxo normal; no meio de uma sequência, volta para ela.
  void _type() {
    if (ref.read(scanSessionProvider).isEmpty) {
      context.pushReplacement(AppRoutes.entryForm);
    } else {
      _openForm(null);
    }
  }

  /// Sair com leituras aceitas: continuar, revisar ou descartar, sempre por escolha.
  Future<void> _leave() async {
    final l10n = AppLocalizations.of(context);
    final count = ref.read(scanSessionProvider).length;
    final pending = _phase == _Phase.reading || (_phase == _Phase.result && _selected != null);
    final generation = ref.read(sessionGenerationProvider);
    final choice = await showTdBottomSheet<_Leave>(
      context,
      builder: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(TdSpace.screen, TdSpace.xs, TdSpace.screen, TdSpace.screen),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l10n.labelScanLeaveTitle(count), style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: TdSpace.xs),
            Text(l10n.labelScanLeaveBody, style: Theme.of(context).textTheme.bodyLarge),
            if (pending) ...[const SizedBox(height: TdSpace.md), TdInlineMessage.warning(l10n.labelScanLeavePending)],
            const SizedBox(height: TdSpace.lg),
            TdPrimaryButton(
              label: l10n.labelScanLeaveContinue,
              onPressed: () => Navigator.of(context).pop(_Leave.stay),
            ),
            const SizedBox(height: TdSpace.sm),
            TdSecondaryButton(
              label: l10n.labelScanReviewList,
              icon: Icons.fact_check_outlined,
              onPressed: () => Navigator.of(context).pop(_Leave.review),
            ),
            const SizedBox(height: TdSpace.sm),
            TdSecondaryButton(
              label: l10n.labelScanLeaveDiscard(count),
              icon: Icons.delete_outline,
              destructive: true,
              onPressed: () => Navigator.of(context).pop(_Leave.discard),
            ),
          ],
        ),
      ),
    );
    if (!mounted || generation != ref.read(sessionGenerationProvider)) {
      return;
    }
    switch (choice) {
      case _Leave.review:
        _review();
      case _Leave.discard:
        _seq++;
        ref.read(scanSessionProvider.notifier).discard();
        context.canPop() ? context.pop() : context.go(AppRoutes.home);
      case _Leave.stay || null:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    // Troca de conta: a leitura em andamento e o resultado na tela deixam de valer.
    ref.listen(sessionGenerationProvider, (_, _) {
      _seq++;
      _closeCamera();
      if (mounted) {
        context.go(AppRoutes.home);
      }
    });
    // A pendência da conferência terminou (resposta chegou): a leitura pode começar.
    ref.listen(addressEntryProvider.select((s) => s.acceptsScans), (_, accepts) {
      if (_gated && accepts) {
        setState(() => _gated = false);
        _open();
      }
    });
    final l10n = AppLocalizations.of(context);
    final session = ref.watch(scanSessionProvider);
    ref.watch(maxStopsProvider);
    if (_gated) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.labelScanTitle)),
        body: SafeArea(top: false, child: PendingReviewNotice(message: l10n.labelScanBlocked)),
      );
    }
    final body = switch (_phase) {
      _Phase.opening => _Centered(child: TdLoadingIndicator(label: l10n.labelScanOpening)),
      _Phase.ready || _Phase.reading => _cameraView(context, l10n),
      _Phase.result => _resultView(context, l10n),
      _Phase.failure => _failureView(context, l10n),
    };
    return PopScope(
      canPop: session.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _leave();
        }
      },
      child: Scaffold(
        appBar: AppBar(title: Text(l10n.labelScanTitle)),
        body: SafeArea(
          top: false,
          child: AnimatedSwitcher(
            duration: TdMotion.of(context, TdMotion.standard),
            child: KeyedSubtree(key: ValueKey(_phase), child: body),
          ),
        ),
      ),
    );
  }

  /// Total na lista, última leitura, desfazer e revisar. Vazio enquanto não há nada na lista.
  List<Widget> _progress(BuildContext context, AppLocalizations l10n) {
    final session = ref.watch(scanSessionProvider);
    final total = ref.watch(addressEntryProvider.select((s) => s.preview.count)) + session.length;
    if (total == 0) {
      return const [];
    }
    final text = Theme.of(context).textTheme;
    final enabled = _phase != _Phase.reading && !_added;
    final unaccepted = _phase == _Phase.result && _selected != null;
    return [
      Semantics(
        liveRegion: true,
        container: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.labelScanTotal(total), style: text.titleMedium),
            if (session.isNotEmpty)
              Text(
                l10n.labelScanLast(_place(session.last)),
                style: text.bodyMedium?.copyWith(color: TdTheme.of(context).colors.textSecondary),
              ),
          ],
        ),
      ),
      Wrap(
        spacing: TdSpace.sm,
        children: [
          if (session.isNotEmpty)
            TdTextButton(
              label: l10n.labelScanUndo,
              onPressed: enabled ? ref.read(scanSessionProvider.notifier).undo : null,
            ),
          // Com uma leitura na tela, "Revisar" avisa antes que ela fica de fora.
          if (!unaccepted || session.isNotEmpty)
            TdTextButton(label: l10n.labelScanReviewList, onPressed: enabled ? (unaccepted ? _leave : _review) : null),
        ],
      ),
    ];
  }

  Widget _cameraView(BuildContext context, AppLocalizations l10n) {
    final reading = _phase == _Phase.reading;
    final progress = _progress(context, l10n);
    final hint = Padding(
      padding: const EdgeInsets.fromLTRB(TdSpace.screen, TdSpace.md, TdSpace.screen, TdSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.labelScanHint, style: Theme.of(context).textTheme.bodyLarge),
          if (progress.isNotEmpty) const SizedBox(height: TdSpace.sm),
          ...progress,
        ],
      ),
    );
    final preview = Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(child: ClipRect(child: _camera?.preview() ?? const SizedBox.shrink())),
        if (reading)
          ColoredBox(
            color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.85),
            child: _Centered(child: TdLoadingIndicator(label: l10n.labelScanReading)),
          ),
      ],
    );
    final actions = Padding(
      padding: const EdgeInsets.all(TdSpace.screen),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TdPrimaryButton(
            label: l10n.labelScanCapture,
            icon: Icons.document_scanner_outlined,
            loading: reading,
            onPressed: reading ? null : _read,
          ),
          const SizedBox(height: TdSpace.sm),
          TdTextButton(label: l10n.labelScanType, onPressed: reading ? null : _type),
        ],
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        // Texto ampliado ou tela baixa: a tela rola e a prévia tem altura fixa, para nada ficar cortado.
        if (MediaQuery.textScalerOf(context).scale(16) > 24 || constraints.maxHeight < 600) {
          return ListView(
            children: [
              hint,
              SizedBox(height: (constraints.maxHeight * 0.45).clamp(200, 320), child: preview),
              actions,
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            hint,
            Expanded(child: preview),
            actions,
          ],
        );
      },
    );
  }

  Widget _failureView(BuildContext context, AppLocalizations l10n) {
    final issue = _issue ?? CameraIssue.unavailable;
    final message = switch (issue) {
      CameraIssue.denied || CameraIssue.deniedPermanently => l10n.labelScanDenied,
      CameraIssue.restricted => l10n.labelScanRestricted,
      CameraIssue.unavailable => l10n.labelScanUnavailable,
    };
    return ListView(
      padding: const EdgeInsets.all(TdSpace.screen),
      children: [
        Semantics(liveRegion: true, child: TdInlineMessage.warning(message)),
        const SizedBox(height: TdSpace.lg),
        TdPrimaryButton(label: l10n.labelScanType, icon: Icons.keyboard_outlined, onPressed: _type),
        if (issue == CameraIssue.denied || issue == CameraIssue.deniedPermanently) ...[
          const SizedBox(height: TdSpace.sm),
          TdSecondaryButton(
            label: l10n.labelScanOpenSettings,
            icon: Icons.settings_outlined,
            onPressed: _ocr.openSettings,
          ),
        ],
        if (issue != CameraIssue.restricted) ...[
          const SizedBox(height: TdSpace.sm),
          TdTextButton(label: l10n.commonRetry, onPressed: _again),
        ],
        const SizedBox(height: TdSpace.lg),
        ..._progress(context, l10n),
      ],
    );
  }

  Widget _resultView(BuildContext context, AppLocalizations l10n) {
    final reading = _reading;
    final selected = _selected;
    final input = selected == null ? null : _resolved(selected);
    final session = ref.read(scanSessionProvider.notifier);
    final repeated = input != null && !_added && session.repeated(input);
    final limit = input == null || _added ? null : session.limitFor(input, maxStops: _maxStops);
    final maxStops = _maxStops;
    final maybeOver =
        input != null && !_added && limit == null && maxStops != null && session.mayExceedStops(input, maxStops);
    final undecided = selected != null && selected.uncertain.any((t) => !_uses.containsKey(t));
    // Com campo faltando, completar em "Editar" (mesmas regras do formulário).
    final blocked =
        _added || undecided || limit != null || (repeated && !_otherParcel) || (input?.validate().isNotEmpty ?? true);
    final text = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.all(TdSpace.screen),
      children: [
        if (_ocrFailed || reading == null || reading.unreadable) ...[
          Semantics(
            liveRegion: true,
            child: TdInlineMessage.warning(_ocrFailed ? l10n.labelScanOcrFailed : l10n.labelScanUnreadable),
          ),
        ] else ...[
          if (reading.recipientMissing) ...[
            Semantics(liveRegion: true, child: TdInlineMessage.warning(l10n.labelScanRecipientMissing)),
            const SizedBox(height: TdSpace.lg),
          ],
          if (reading.needsChoice) ...[
            Text(
              reading.addresses.length > 1 ? l10n.labelScanChoose : l10n.labelScanChooseOne,
              style: text.titleMedium,
            ),
            const SizedBox(height: TdSpace.sm),
            TdGroupedSection(
              children: [
                for (final (i, a) in reading.addresses.indexed)
                  TdChoiceTile(
                    title: _summary(a.input),
                    subtitle: switch (a.role) {
                      LabelRole.recipient => l10n.labelRoleRecipient,
                      LabelRole.sender => l10n.labelRoleSender,
                      LabelRole.unknown => l10n.labelRoleUnknown,
                    },
                    selected: _chosen == i,
                    onTap: () => setState(() {
                      if (_chosen != i) {
                        _uses.clear();
                      }
                      _chosen = i;
                      _otherParcel = false;
                    }),
                  ),
              ],
            ),
            const SizedBox(height: TdSpace.lg),
          ],
          if (selected != null && input != null) ...[
            Semantics(liveRegion: true, child: TdInlineMessage.info(l10n.labelScanReview)),
            const SizedBox(height: TdSpace.md),
            _Fields(input: input),
            for (final doubt in selected.doubts) ...[
              const SizedBox(height: TdSpace.sm),
              TdInlineMessage.warning(switch (doubt) {
                LabelDoubt.numberMissing => l10n.labelDoubtNumber,
                LabelDoubt.postalCodeIncomplete => l10n.labelDoubtCepIncomplete,
                LabelDoubt.postalCodeMissing => l10n.labelDoubtCepMissing,
                LabelDoubt.localityMissing => l10n.labelDoubtLocality,
                LabelDoubt.districtUncertain => l10n.labelDoubtDistrict,
              }),
            ],
            // Pode ser bairro, complemento ou o nome de alguém: a pessoa decide antes de adicionar.
            for (final part in selected.uncertain) ...[
              const SizedBox(height: TdSpace.md),
              Text(l10n.labelUncertainQuestion(part), style: text.titleMedium),
              const SizedBox(height: TdSpace.sm),
              TdGroupedSection(
                key: ValueKey('uncertain-$part'),
                children: [
                  if (selected.input.district.isEmpty)
                    TdChoiceTile(
                      title: l10n.entryDistrict,
                      selected: _uses[part] == _Use.district,
                      onTap: () => _use(part, _Use.district),
                    ),
                  TdChoiceTile(
                    title: l10n.entryComplement,
                    selected: _uses[part] == _Use.complement,
                    onTap: () => _use(part, _Use.complement),
                  ),
                  TdChoiceTile(
                    title: l10n.labelUncertainDiscard,
                    selected: _uses[part] == _Use.discard,
                    onTap: () => _use(part, _Use.discard),
                  ),
                ],
              ),
            ],
            if (repeated) ...[
              const SizedBox(height: TdSpace.md),
              TdInlineMessage.warning(l10n.labelScanRepeated),
              const SizedBox(height: TdSpace.sm),
              TdGroupedSection(
                children: [
                  TdChoiceTile(
                    title: l10n.labelScanOtherParcel,
                    selected: _otherParcel,
                    onTap: () => setState(() => _otherParcel = !_otherParcel),
                  ),
                ],
              ),
            ],
            if (limit != null) ...[
              const SizedBox(height: TdSpace.md),
              TdInlineMessage.error(switch (limit) {
                ScanLimit.lineTooLong => l10n.entryErrorTooLong,
                ScanLimit.tooManyLines => l10n.labelScanLimitLines(ImportLimits.maxLines),
                ScanLimit.tooManyChars => l10n.entryTooManyChars(ImportLimits.maxChars),
                ScanLimit.planStops => l10n.labelScanLimitPlan(_maxStops ?? 0),
              }),
            ] else if (maybeOver) ...[
              const SizedBox(height: TdSpace.md),
              TdInlineMessage.warning(l10n.labelScanLimitMaybe(maxStops)),
            ],
            if (limit == null && input.validate().isNotEmpty) ...[
              const SizedBox(height: TdSpace.sm),
              Text(l10n.labelScanIncomplete, style: text.bodyLarge),
            ],
            const SizedBox(height: TdSpace.lg),
            TdPrimaryButton(
              label: l10n.labelScanAddNext,
              icon: Icons.document_scanner_outlined,
              onPressed: blocked ? null : () => _addAndNext(input),
            ),
            const SizedBox(height: TdSpace.sm),
            TdSecondaryButton(
              label: l10n.labelScanAdd,
              icon: Icons.playlist_add,
              onPressed: blocked ? null : () => _add(input),
            ),
            const SizedBox(height: TdSpace.sm),
            TdSecondaryButton(
              label: l10n.labelScanEdit,
              icon: Icons.edit_outlined,
              onPressed: _added ? null : () => _openForm(input),
            ),
          ],
        ],
        const SizedBox(height: TdSpace.sm),
        TdTextButton(label: l10n.labelScanRetry, onPressed: _added ? null : _again),
        if (_ocrFailed || reading == null || reading.unreadable || reading.recipientMissing)
          TdTextButton(label: l10n.labelScanType, onPressed: _type),
        const SizedBox(height: TdSpace.lg),
        ..._progress(context, l10n),
      ],
    );
  }
}

String _place(AddressInput a) => [a.street, if (a.noNumber) 'S/N' else a.number].where((s) => s.isNotEmpty).join(', ');

String _summary(AddressInput a) => [
  _place(a),
  [a.city, a.state].where((s) => s.isNotEmpty).join(' - '),
].where((s) => s.isNotEmpty).join(' · ');

class _Fields extends StatelessWidget {
  const _Fields({required this.input});

  final AddressInput input;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final a = input;
    String show(String v) => v.isEmpty ? l10n.labelFieldEmpty : v;
    return TdGroupedSection(
      children: [
        TdSettingsTile(title: l10n.entryStreet, value: show(a.street)),
        TdSettingsTile(title: l10n.entryNumber, value: a.noNumber ? 'S/N' : show(a.number)),
        if (a.complement.isNotEmpty) TdSettingsTile(title: l10n.entryComplement, value: a.complement),
        TdSettingsTile(title: l10n.entryDistrict, value: show(a.district)),
        TdSettingsTile(title: l10n.entryCity, value: show(a.city)),
        TdSettingsTile(title: l10n.entryState, value: show(a.state)),
        TdSettingsTile(title: l10n.entryPostalCode, value: show(a.postalCode)),
      ],
    );
  }
}

class _Centered extends StatelessWidget {
  const _Centered({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(padding: const EdgeInsets.all(TdSpace.screen), child: child),
  );
}
