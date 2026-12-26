import 'dart:async';
import 'dart:math' show Point;
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show PlatformException, Uint8List;
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/design/design.dart';
import '../data/map_source.dart';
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

  bool _authorized = false;
  MapLibreMapController? _map;
  Symbol? _marker;
  bool _styled = false;
  bool _drawn = false;
  int _tap = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_authorize());
  }

  /// Antes de criar o mapa: o primeiro bloco já precisa sair autorizado.
  Future<void> _authorize() async {
    await setHttpHeaders(widget.spec.style.headers);
    if (mounted) {
      setState(() => _authorized = true);
    }
  }

  @override
  void didUpdateWidget(MapLibreMapView old) {
    super.didUpdateWidget(old);
    if (old.spec.picked != widget.spec.picked) {
      unawaited(_guard(_mark));
    }
  }

  /// O mapa pode ser desmontado ou refeito no meio de uma chamada; quem decide o estado é a tela, não este erro.
  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } on PlatformException {
      // Sem detalhe em log: a mensagem nativa pode trazer a região vista.
    }
  }

  Future<void> _onStyle() => _guard(() async {
    final map = _map;
    if (map == null || !mounted) {
      return;
    }
    if (_drawn) {
      _drawn = false;
      widget.spec.onReset();
    }
    _marker = null;
    final colors = TdTheme.of(context).colors;
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final image = await _pinImage(colors.error, colors.surface, ratio);
    await map.addImage(_pin, image, false, ratio);
    await map.setSymbolIconAllowOverlap(true);
    _styled = true;
    await _mark();
    await _checkDrawn();
  });

  Future<void> _mark() async {
    final (map, point) = (_map, widget.spec.picked);
    if (map == null || !_styled || !mounted) {
      return;
    }
    final marker = _marker;
    if (point == null) {
      _marker = null;
      if (marker != null) {
        await map.removeSymbol(marker);
      }
      return;
    }
    final options = SymbolOptions(geometry: LatLng(point.lat, point.lng), iconImage: _pin, iconAnchor: 'bottom');
    if (marker != null) {
      await map.updateSymbol(marker, options);
    } else {
      _marker = await map.addSymbol(options);
    }
  }

  /// "Estilo carregado" não é mapa na tela: só está pronto quando há dados desenhados.
  Future<void> _checkDrawn() async {
    final size = context.size;
    if (_drawn || !_styled || size == null || !await _hasMap(Offset.zero & size)) {
      return;
    }
    if (mounted && !_drawn) {
      _drawn = true;
      widget.spec.onReady();
    }
  }

  Future<bool> _hasMap(Rect area) async {
    final found = await _map?.queryRenderedFeaturesInRect(area, widget.spec.style.layers, null);
    return found != null && found.isNotEmpty;
  }

  Future<void> _onTap(Point<double> at, LatLng place) => _guard(() async {
    final tap = ++_tap;
    final zoom = _map?.cameraPosition?.zoom;
    final MapTap result;
    if (zoom != null && zoom < MapLibreMapView.minPickZoom) {
      result = const TooFarTap();
    } else if (!await _hasMap(Rect.fromCenter(center: Offset(at.x, at.y), width: 160, height: 160))) {
      result = const BlankTap();
    } else {
      result = PointTap(place.latitude, place.longitude);
    }
    if (mounted && tap == _tap) {
      widget.spec.onTap(result);
    }
  });

  @override
  Widget build(BuildContext context) {
    if (!_authorized) {
      return const SizedBox.shrink();
    }
    final center = widget.spec.center;
    final from = center ?? servedArea;
    return MapLibreMap(
      styleString: widget.spec.style.json,
      initialCameraPosition: CameraPosition(
        target: LatLng(from.lat, from.lng),
        zoom: center == null ? MapLibreMapView._areaZoom : MapLibreMapView._placeZoom,
      ),
      onMapCreated: (map) => _map = map,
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
