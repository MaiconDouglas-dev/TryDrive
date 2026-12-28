import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/design/design.dart';
import '../../../l10n/app_localizations.dart';
import '../data/map_source.dart';
import '../domain/delivery_point.dart';
import 'maplibre_map_view.dart';

/// Desenha o mapa onde a pessoa escolhe o ponto. [center] só enquadra o mapa: não é uma escolha. [onPicked] é chamado
/// apenas quando a pessoa indica um ponto, nunca pelo movimento da câmera. [onLost]: a escolha anterior deixa de valer,
/// porque um novo toque começou ou o mapa sumiu.
typedef MapSurfaceBuilder = Widget Function(
  BuildContext context, {
  required DeliveryPoint? center,
  required void Function(double lat, double lng) onPicked,
  required VoidCallback onLost,
});

/// O mapa em uso. Null sem provedor configurado: sem ele, o ajuste não aparece.
final mapSurfaceProvider = Provider<MapSurfaceBuilder?>((ref) {
  final source = ref.watch(mapSourceProvider);
  return source == null
      ? null
      : (context, {required center, required onPicked, required onLost}) =>
            MapSurface(source: source, center: center, onPicked: onPicked, onLost: onLost);
});

/// O que o mapa nativo recebe e avisa. Cada carregamento tem o seu: avisos de um mapa anterior são descartados.
class NativeMapSpec {
  const NativeMapSpec({
    required this.style,
    required this.center,
    required this.onReady,
    required this.onReset,
    required this.onFailed,
    required this.onTapStart,
    required this.onTap,
  });

  final MapStyle style;
  final DeliveryPoint? center;

  /// Há mapa desenhado na tela.
  final VoidCallback onReady;

  /// O mapa nativo foi refeito depois de pronto.
  final VoidCallback onReset;

  /// O mapa nativo não pôde ser configurado.
  final VoidCallback onFailed;

  /// Um toque começou: a escolha anterior já não vale, mesmo que este não dê em nada.
  final VoidCallback onTapStart;

  /// Como o toque terminou. Um ponto só chega aqui com o pino já desenhado nele.
  final void Function(MapTap tap) onTap;
}

sealed class MapTap {
  const MapTap();
}

final class PointTap extends MapTap {
  const PointTap(this.lat, this.lng);

  final double lat;
  final double lng;
}

/// Longe demais para apontar uma entrega.
final class TooFarTap extends MapTap {
  const TooFarTap();
}

/// Não há mapa desenhado onde a pessoa tocou.
final class BlankTap extends MapTap {
  const BlankTap();
}

typedef NativeMapBuilder = Widget Function(NativeMapSpec spec);

final nativeMapProvider = Provider<NativeMapBuilder>(
  (_) =>
      (spec) => MapLibreMapView(spec: spec),
);

/// Carrega o mapa ao abrir, mostra o andamento e as falhas, e só repassa toques feitos num mapa desenhado.
class MapSurface extends ConsumerStatefulWidget {
  const MapSurface({
    required this.source,
    required this.center,
    required this.onPicked,
    required this.onLost,
    super.key,
  });

  /// Tempo máximo entre o provedor responder e o mapa aparecer.
  static const drawTimeout = Duration(seconds: 20);

  final MapSource source;
  final DeliveryPoint? center;
  final void Function(double lat, double lng) onPicked;
  final VoidCallback onLost;

  @override
  ConsumerState<MapSurface> createState() => _MapSurfaceState();
}

class _MapSurfaceState extends ConsumerState<MapSurface> {
  /// Muda a cada carregamento: o que chega de um anterior não vale.
  int _load = 0;
  Brightness? _brightness;
  MapStyle? _style;
  MapFailure? _failure;
  bool _ready = false;
  MapTap? _refused;
  Timer? _timeout;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final brightness = Theme.of(context).brightness;
    if (brightness != _brightness) {
      _brightness = brightness;
      unawaited(_start());
    }
  }

  @override
  void dispose() {
    _timeout?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    final load = ++_load;
    _timeout?.cancel();
    final hadMap = _ready;
    _style = null;
    _failure = null;
    _ready = false;
    _refused = null;
    if (hadMap) {
      // Pode ser chamado durante a troca de tema, no meio da montagem da tela.
      WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? widget.onLost() : null);
    }
    try {
      final style = await widget.source.load(dark: _brightness == Brightness.dark, around: widget.center ?? servedArea);
      if (mounted && load == _load) {
        setState(() => _style = style);
        _waitForDrawing(load);
      }
    } on MapFailure catch (failure) {
      _fail(load, failure);
    }
  }

  void _waitForDrawing(int load) {
    _timeout?.cancel();
    _timeout = Timer(MapSurface.drawTimeout, () => _fail(load, MapFailure.offline));
  }

  void _fail(int load, MapFailure failure) {
    if (mounted && load == _load) {
      _load++;
      setState(() {
        _failure = failure;
        _style = null;
        _ready = false;
      });
    }
  }

  void _onReady(int load) {
    if (mounted && load == _load && !_ready) {
      _timeout?.cancel();
      setState(() => _ready = true);
    }
  }

  void _onReset(int load) {
    if (mounted && load == _load && _ready) {
      setState(() => _ready = false);
      _waitForDrawing(load);
      widget.onLost();
    }
  }

  /// A pessoa quis outro lugar: o ponto anterior não pode ser confirmado no lugar dele, nem enquanto o mapa responde.
  void _onTapStart(int load) {
    if (mounted && load == _load && _ready) {
      if (_refused != null) {
        setState(() => _refused = null);
      }
      widget.onLost();
    }
  }

  void _onTap(int load, MapTap tap) {
    if (!mounted || load != _load || !_ready) {
      return;
    }
    setState(() => _refused = tap is PointTap ? null : tap);
    if (tap is PointTap) {
      widget.onPicked(tap.lat, tap.lng);
    } else {
      widget.onLost();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = TdTheme.of(context).colors;
    final (style, failure, load) = (_style, _failure, _load);
    if (failure != null) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(TdSpace.screen),
          child: TdErrorView(
            title: l10n.mapFailedTitle,
            message: failure == MapFailure.offline ? l10n.mapOffline : l10n.mapUnavailable,
            onRetry: () => setState(() => unawaited(_start())),
          ),
        ),
      );
    }
    final refused = switch (_refused) {
      TooFarTap() => l10n.mapTooFar,
      BlankTap() => l10n.mapBlank,
      _ => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (refused != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(TdSpace.screen, 0, TdSpace.screen, TdSpace.sm),
            child: TdInlineMessage.warning(refused),
          ),
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (style != null)
                Semantics(
                  label: l10n.mapLabel,
                  child: KeyedSubtree(
                    key: ValueKey(load),
                    child: ref.watch(nativeMapProvider)(
                      NativeMapSpec(
                        style: style,
                        center: widget.center,
                        onReady: () => _onReady(load),
                        onReset: () => _onReset(load),
                        onFailed: () => _fail(load, MapFailure.unavailable),
                        onTapStart: () => _onTapStart(load),
                        onTap: (tap) => _onTap(load, tap),
                      ),
                    ),
                  ),
                ),
              if (!_ready)
                ColoredBox(
                  color: colors.background,
                  child: Center(child: TdLoadingIndicator(label: l10n.mapLoading)),
                ),
            ],
          ),
        ),
        // Crédito exigido pelo provedor e pelos dados, sempre à vista; os links ficam no botão (i) do mapa.
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: TdSpace.screen, vertical: TdSpace.xs),
          child: Text(l10n.mapCredit, style: Theme.of(context).textTheme.bodySmall),
        ),
      ],
    );
  }
}
