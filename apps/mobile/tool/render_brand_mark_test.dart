// Gera a imagem da splash nativa do iOS a partir do mesmo desenho do app (BrandMarkPainter).
// Rode depois de mudar a marca:  flutter test tool/render_brand_mark_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:delivery_intelligence/core/design/components/brand_mark.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('renderiza LaunchImage @1x/@2x/@3x (120 pt)', () async {
    const dir = 'ios/Runner/Assets.xcassets/LaunchImage.imageset';
    for (final (scale, name) in [(1, 'LaunchImage.png'), (2, 'LaunchImage@2x.png'), (3, 'LaunchImage@3x.png')]) {
      final side = 120.0 * scale;
      final recorder = ui.PictureRecorder();
      const BrandMarkPainter().paint(ui.Canvas(recorder), ui.Size.square(side));
      final image = await recorder.endRecording().toImage(side.toInt(), side.toInt());
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$dir/$name').writeAsBytesSync(png!.buffer.asUint8List());
    }
  });
}
