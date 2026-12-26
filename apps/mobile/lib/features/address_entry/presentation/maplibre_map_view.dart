import 'dart:async';
import 'dart:math' show Point;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/services.dart' show Uint8List;
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/design/design.dart';
import '../data/map_source.dart';
import '../domain/delivery_point.dart';
import 'map_surface.dart';

/// O mapa nativo (MapLibre, ADR-0006). Sem localização do aparelho: nenhuma permissão é pedida.
class MapLibreMapView extends StatefulWidget {
  const MapLibreMapView({required this.spec, super.key});

  /// Abaixo disto um toque erra a casa por dezenas de metros.
  static const minPickZoom = 15.0;
  static const _placeZoom = 17.0;
  static const _areaZoom = 8.5;

  final NativeMapSpec spec;

  @override
  State<MapLibreMapView> createState() => _MapLibreMapViewState();
}

class _MapLibreMapViewState extends State<MapLibreMapView> {
  static const _pin = 'ponto';

  /// O mapa nasce sem nada remoto; o estilo do provedor só entra depois de o filtro da chave estar no lugar.
  static const _blank = '{"version":8,"sources":{},"layers":[]}';

  /// Os cabeçalhos do SDK valem para o processo inteiro. Só o último mapa que os pôs pode tirá-los.
  static Object? _headersOwner;

  MapLibreMapController? _map;
  bool _drawn = false;

  /// Muda a cada carga de estilo: o que foi pedido ao anterior não vale.
  int _style = 0;

  /// O estilo que já tem a imagem do pino.
  int? _styled;

  /// Muda a cada toque, troca de estilo e saída: o que um toque anterior concluir não vale.
  int _turn = 0;

  /// Os pinos entram e saem um por vez.
  Future<void> _marking = Future.value();

  Offset? _down;
  int _fingers = 0;

  /// Antes de o mapa ser desmontado, enquanto o SDK ainda atende.
  @override
  void deactivate() {
    _turn++;
    _style++;
    final map = _map;
    if (map != null && identical(_headersOwner, this)) {
      _headersOwner = null;
      unawaited(_guard(() => map.setCustomHeaders(const {}, const [])));
    }
    super.deactivate();
  }

  /// O mapa pode ser desmontado ou refeito no meio de uma chamada; quem decide o estado é a tela, não este erro. Falso se
  /// falhou. Sem detalhe em log: a mensagem nativa pode trazer a região vista.
  Future<bool> _guard(Future<void> Function() action) async {
    try {
      await action();
      return true;
    } on Exception {
      return false;
    }
  }

  Future<void> _onCreated(MapLibreMapController map) async {
    if (!mounted) {
      return;
    }
    _map = map;
    _headersOwner = this;
    final style = widget.spec.style;
    final loaded = await _guard(() async {
      // Com filtro, e nunca `setHttpHeaders`: aquele manda a chave a qualquer endereço citado no estilo. O SDK confere o
      // filtro a cada pedido, inclusive depois de um redirecionamento.
      await map.setCustomHeaders(style.headers, ['^${RegExp.escape(style.origin.origin)}/']);
      if (mounted) {
        await map.setStyle(style.json);
      }
    });
    if (!loaded && mounted) {
      widget.spec.onFailed();
    }
  }

  Future<void> _onStyle() async {
    final map = _map;
    if (map == null || !mounted) {
      return;
    }
    _turn++;
    final style = ++_style;
    if (_drawn) {
      _drawn = false;
      widget.spec.onReset();
    }
    final colors = TdTheme.of(context).colors;
    final ratio = MediaQuery.devicePixelRatioOf(context);
    await _guard(() async {
      final image = await _pinImage(colors.error, colors.surface, ratio);
      if (style != _style) {
        return;
      }
      await map.addImage(_pin, image, false, ratio);
      await map.setSymbolIconAllowOverlap(true);
      if (style == _style) {
        _styled = style;
        await _checkDrawn();
      }
    });
  }

  /// "Estilo carregado" não é mapa na tela: só está pronto quando há dados desenhados.
  Future<void> _checkDrawn() async {
    final style = _style;
    final size = mounted ? context.size : null;
    if (_drawn || _styled != style || size == null || !await _hasMap(Offset.zero & size)) {
      return;
    }
    if (mounted && !_drawn && style == _style) {
      _drawn = true;
      widget.spec.onReady();
    }
  }

  Future<bool> _hasMap(Rect area) async {
    final found = await _map?.queryRenderedFeaturesInRect(area, widget.spec.style.layers, null);
    return found != null && found.isNotEmpty;
  }

  /// A escolha anterior acaba aqui, com o pino dela. Devolve a vez deste toque.
  int _startTap() {
    final turn = ++_turn;
    widget.spec.onTapStart();
    unawaited(_guard(() => _mark(null, turn)));
    return turn;
  }

  Future<void> _onTap(Point<double> at, LatLng place) async {
    if (!mounted) {
      return;
    }
    final turn = _startTap();
    MapTap result = const BlankTap();
    final answered = await _guard(() async => result = await _resolve(at, place, turn));
    if (mounted && turn == _turn) {
      widget.spec.onTap(answered ? result : const BlankTap());
    }
  }

  Future<MapTap> _resolve(Point<double> at, LatLng place, int turn) async {
    final zoom = _map?.cameraPosition?.zoom;
    if (zoom == null || zoom.isNaN || zoom < MapLibreMapView.minPickZoom) {
      return const TooFarTap();
    }
    final point = DeliveryPoint.tryFrom(place.latitude, place.longitude);
    if (point == null || !await _hasMap(Rect.fromCenter(center: Offset(at.x, at.y), width: 160, height: 160))) {
      return const BlankTap();
    }
    await _mark(point, turn);
    return PointTap(point.lat, point.lng);
  }

  /// Deixa só o pino de [point], ou nenhum, se [turn] ainda valer quando chegar a sua vez.
  Future<void> _mark(DeliveryPoint? point, int turn) {
    final done = _marking.then((_) async {
      final map = _map;
      if (map == null || turn != _turn) {
        return;
      }
      if (map.symbols.isNotEmpty) {
        await map.clearSymbols();
      }
      if (point != null && turn == _turn) {
        await map.addSymbol(
          SymbolOptions(geometry: LatLng(point.lat, point.lng), iconImage: _pin, iconAnchor: 'bottom'),
        );
      }
    });
    _marking = done.catchError((Object _) {}); // quem pediu recebe o erro por `done`; a fila segue
    return done;
  }

  /// O SDK espera para saber se é toque duplo antes de avisar. A escolha anterior já não vale desde que o dedo saiu;
  /// arrastar e aproximar não contam.
  void _onUp(PointerUpEvent event) {
    final down = _down;
    _down = null;
    if (down != null && _drawn && (event.position - down).distance <= kTouchSlop) {
      _startTap();
    }
  }

  @override
  Widget build(BuildContext context) {
    final center = widget.spec.center;
    final from = center ?? servedArea;
    final map = MapLibreMap(
      styleString: _blank,
      initialCameraPosition: CameraPosition(
        target: LatLng(from.lat, from.lng),
        zoom: center == null ? MapLibreMapView._areaZoom : MapLibreMapView._placeZoom,
      ),
      onMapCreated: (map) => unawaited(_onCreated(map)),
      onStyleLoadedCallback: () => unawaited(_onStyle()),
      onMapIdle: () => unawaited(_guard(_checkDrawn)),
      onMapClick: (at, place) => unawaited(_onTap(at, place)),
      featureTapsTriggersMapClick: true, // tocar no próprio pino também reposiciona
      trackCameraPosition: true,
      annotationOrder: const [AnnotationType.symbol],
      annotationConsumeTapEvents: const [AnnotationType.symbol],
      rotateGesturesEnabled: false,
      tiltGesturesEnabled: false,
      compassEnabled: false,
      panInertia: MediaQuery.disableAnimationsOf(context) ? PanInertia.none : PanInertia.normal,
      attributionButtonColor: TdTheme.of(context).colors.textPrimary,
    );
    return Listener(
      // Um segundo dedo é gesto de zoom, não toque.
      onPointerDown: (event) {
        _down = _fingers++ == 0 ? event.position : null;
      },
      onPointerUp: (event) {
        _fingers--;
        _onUp(event);
      },
      onPointerCancel: (_) {
        _fingers--;
        _down = null;
      },
      child: map,
    );
  }

  static Future<Uint8List> _pinImage(Color fill, Color border, double ratio) async {
    const size = 44.0;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(ratio);
    void glyph(IconData icon, double size, Color color, double inset) {
      final painter = TextPainter(
        text: TextSpan(
          text: String.fromCharCode(icon.codePoint),
          style: TextStyle(fontSize: size, fontFamily: icon.fontFamily, package: icon.fontPackage, color: color),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      painter
        ..paint(canvas, Offset(inset, inset))
        ..dispose();
    }

    glyph(Icons.place, size, border, 0);
    glyph(Icons.place, size - 6, fill, 3);
    final image = await recorder.endRecording().toImage((size * ratio).round(), (size * ratio).round());
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return bytes!.buffer.asUint8List();
  }
}
