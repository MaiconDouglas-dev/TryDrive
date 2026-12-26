import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/api/generated/delivery_api.dart';
import '../../../core/design/design.dart';
import '../../../l10n/app_localizations.dart';
import '../application/address_entry_controller.dart';
import '../domain/delivery_point.dart';
import 'entry_messages.dart';

/// Desenha o mapa onde a pessoa escolhe o ponto. [center] só enquadra o mapa: não é uma escolha. [onPicked] é chamado
/// apenas quando a pessoa indica um ponto, nunca pelo movimento inicial da câmera.
typedef MapSurfaceBuilder = Widget Function(
  BuildContext context, {
  required DeliveryPoint? center,
  required DeliveryPoint? picked,
  required void Function(double lat, double lng) onPicked,
});

/// O mapa em uso. Null enquanto não houver provedor aprovado (CTO REVIEW 014-B.2): sem ele, o ajuste não aparece.
final mapSurfaceProvider = Provider<MapSurfaceBuilder?>((_) => null);

/// "Ajustar no mapa": devolve o ponto confirmado em "Usar este ponto", ou null ao cancelar ou voltar. Não grava nada.
class LocationPickerScreen extends ConsumerStatefulWidget {
  const LocationPickerScreen({required this.surface, required this.batchId, required this.line, super.key});

  final MapSurfaceBuilder surface;
  final String batchId;

  /// A linha como estava ao abrir.
  final LineResponse line;

  static Route<DeliveryPoint> route(BuildContext context, LocationPickerScreen screen) =>
      MediaQuery.disableAnimationsOf(context)
      ? PageRouteBuilder<DeliveryPoint>(
          pageBuilder: (_, _, _) => screen,
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
        )
      : MaterialPageRoute<DeliveryPoint>(builder: (_) => screen);

  @override
  ConsumerState<LocationPickerScreen> createState() => _LocationPickerScreenState();
}

class _LocationPickerScreenState extends ConsumerState<LocationPickerScreen> {
  DeliveryPoint? _picked;
  bool _closed = false;

  void _close([DeliveryPoint? point]) {
    if (!_closed) {
      _closed = true;
      Navigator.of(context).pop(point);
    }
  }

  /// Onde o mapa abre: o local atual ou, sem ele, o primeiro candidato.
  DeliveryPoint? get _center {
    final geo = widget.line.geo;
    final candidate = geo?.candidates?.firstOrNull;
    return DeliveryPoint.tryFrom(geo?.location?.lat, geo?.location?.lng) ??
        DeliveryPoint.tryFrom(candidate?.lat, candidate?.lng);
  }

  @override
  Widget build(BuildContext context) {
    // O lote deixou de existir (troca de conta, descarte): a tela sai junto.
    ref.listen(addressEntryProvider.select((s) => s.batch?.id), (_, id) {
      if (id != widget.batchId) {
        _close();
      }
    });
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final picked = _picked;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.reviewAdjust)),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Endereço e número sempre à vista; com texto grande, este bloco rola e o mapa continua com espaço.
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: constraints.maxHeight * 0.4),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(TdSpace.screen, TdSpace.sm, TdSpace.screen, TdSpace.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Semantics(header: true, child: Text(lineTitle(l10n, widget.line), style: text.titleLarge)),
                      const SizedBox(height: TdSpace.xs),
                      Text(linePlace(l10n, widget.line), style: text.bodyMedium),
                      const SizedBox(height: TdSpace.sm),
                      Semantics(
                        liveRegion: true,
                        child: Text(picked == null ? l10n.adjustHint : l10n.adjustPicked, style: text.bodyMedium),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: widget.surface(
                  context,
                  center: _center,
                  picked: picked,
                  onPicked: (lat, lng) {
                    final point = DeliveryPoint.tryFrom(lat, lng);
                    if (mounted && point != null) {
                      setState(() => _picked = point);
                    }
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(TdSpace.screen, TdSpace.md, TdSpace.screen, TdSpace.sm),
                child: TdPrimaryButton(
                  label: l10n.adjustUse,
                  icon: Icons.place_outlined,
                  onPressed: picked == null ? null : () => _close(picked),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(TdSpace.screen, 0, TdSpace.screen, TdSpace.sm),
                child: TdTextButton(label: l10n.adjustCancel, onPressed: _close),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
