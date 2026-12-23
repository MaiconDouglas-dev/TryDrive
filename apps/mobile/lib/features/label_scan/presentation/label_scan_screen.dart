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
import '../data/label_scan_device.dart';
import '../domain/label_parser.dart';

/// Leitura de UMA etiqueta com a câmera (ciclo 3.2.2), com o veículo parado.
///
/// A câmera só é pedida depois do toque em "Ler etiqueta". A foto é lida no aparelho e apagada em seguida; só os
/// campos de entrega ficam, e só vão para o rascunho quando a pessoa toca em "Adicionar à lista". Nada é enviado
/// ao servidor antes de "Verificar endereços", como na digitação e na colagem.
class LabelScanScreen extends ConsumerStatefulWidget {
  const LabelScanScreen({super.key});

  /// Tempos medidos (abertura da câmera até a prévia; leitura da foto). Só para medição em teste.
  @visibleForTesting
  static void Function(String phase, Duration elapsed)? onTiming;

  @override
  ConsumerState<LabelScanScreen> createState() => _LabelScanScreenState();
}

/// O que a pessoa disse sobre um trecho não identificado da etiqueta.
enum _Use { district, complement, discard }

enum _Phase { opening, ready, reading, result, failure }

class _LabelScanScreenState extends ConsumerState<LabelScanScreen> with WidgetsBindingObserver {
  late final LabelOcr _ocr = ref.read(labelOcrProvider);
  LabelCamera? _camera;
  _Phase _phase = _Phase.opening;
  CameraIssue? _issue;
  bool _ocrFailed = false;
  LabelReading? _reading;
  int? _chosen;
  bool _added = false;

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
    _open();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _seq++;
    _stopWaitingFrame();
    _closeCamera();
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
      _open();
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
    setState(() => _phase = _Phase.ready);
  }

  Future<void> _read() async {
    final camera = _camera;
    if (_phase != _Phase.ready || camera == null) {
      return;
    }
    final seq = ++_seq;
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
      final lines = await _ocr.recognize(path);
      LabelScanScreen.onTiming?.call('ocr', watch.elapsed);
      if (seq != _seq || !mounted) {
        return;
      }
      final reading = parseLabel(lines);
      final recipient = reading.recipient;
      setState(() {
        _reading = reading;
        _chosen = recipient == null ? null : reading.addresses.indexOf(recipient);
        _phase = _Phase.result;
        _added = false;
        _uses.clear();
      });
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

  void _again() {
    setState(() {
      _reading = null;
      _chosen = null;
      _ocrFailed = false;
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

  void _add(AddressInput input) {
    if (_added || ref.read(addressEntryProvider).busy) {
      return;
    }
    setState(() => _added = true);
    ref.read(addressEntryProvider.notifier).appendLine(input.toLine());
    context.pushReplacement(AppRoutes.entryReview);
  }

  void _edit(AddressInput input) {
    if (_added) {
      return;
    }
    context.pushReplacement(AppRoutes.entryForm, extra: input);
  }

  void _type() => context.pushReplacement(AppRoutes.entryForm);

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
    final l10n = AppLocalizations.of(context);
    final body = switch (_phase) {
      _Phase.opening => _Centered(child: TdLoadingIndicator(label: l10n.labelScanOpening)),
      _Phase.ready || _Phase.reading => _cameraView(context, l10n),
      _Phase.result => _resultView(context, l10n),
      _Phase.failure => _failureView(context, l10n),
    };
    return Scaffold(
      appBar: AppBar(title: Text(l10n.labelScanTitle)),
      body: SafeArea(
        top: false,
        child: AnimatedSwitcher(
          duration: TdMotion.of(context, TdMotion.standard),
          child: KeyedSubtree(key: ValueKey(_phase), child: body),
        ),
      ),
    );
  }

  Widget _cameraView(BuildContext context, AppLocalizations l10n) {
    final reading = _phase == _Phase.reading;
    final hint = Padding(
      padding: const EdgeInsets.fromLTRB(TdSpace.screen, TdSpace.md, TdSpace.screen, TdSpace.md),
      child: Text(l10n.labelScanHint, style: Theme.of(context).textTheme.bodyLarge),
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
    // Texto ampliado: a tela rola e a prévia tem altura fixa, para nada ficar cortado.
    if (MediaQuery.textScalerOf(context).scale(16) > 24) {
      return ListView(
        children: [
          hint,
          SizedBox(height: 320, child: preview),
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
      ],
    );
  }

  Widget _resultView(BuildContext context, AppLocalizations l10n) {
    final reading = _reading;
    final selected = _selected;
    final input = selected == null ? null : _resolved(selected);
    final undecided = selected != null && selected.uncertain.any((t) => !_uses.containsKey(t));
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
            if (input.validate().isNotEmpty) ...[
              const SizedBox(height: TdSpace.sm),
              Text(l10n.labelScanIncomplete, style: text.bodyLarge),
            ],
            const SizedBox(height: TdSpace.lg),
            TdPrimaryButton(
              label: l10n.labelScanAdd,
              icon: Icons.playlist_add,
              // Com campo faltando, completar em "Editar" (mesmas regras do formulário).
              onPressed: _added || undecided || input.validate().isNotEmpty ? null : () => _add(input),
            ),
            const SizedBox(height: TdSpace.sm),
            TdSecondaryButton(
              label: l10n.labelScanEdit,
              icon: Icons.edit_outlined,
              onPressed: _added ? null : () => _edit(input),
            ),
          ],
        ],
        const SizedBox(height: TdSpace.sm),
        TdTextButton(label: l10n.labelScanRetry, onPressed: _added ? null : _again),
        if (_ocrFailed || reading == null || reading.unreadable || reading.recipientMissing)
          TdTextButton(label: l10n.labelScanType, onPressed: _type),
      ],
    );
  }
}

String _summary(AddressInput a) => [
  [a.street, if (a.noNumber) 'S/N' else a.number].where((s) => s.isNotEmpty).join(', '),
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
