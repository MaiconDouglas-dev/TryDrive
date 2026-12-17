import 'package:material_ui/material_ui.dart';

import '../tokens.dart';

/// Marca **provisória** (sem identidade definitiva aprovada): quadrado verde-limão com um traço de rota entre duas
/// paradas. A mesma geometria gera a splash nativa (Android: drawable/brand_mark.xml; iOS: LaunchImage, renderizada
/// por tool/render_brand_mark_test.dart). Trocar a marca = trocar este desenho e regenerar as imagens.
class TdBrandMark extends StatelessWidget {
  const TdBrandMark({this.size = 120, super.key});

  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(size: Size.square(size), painter: const BrandMarkPainter()),
  );
}

/// Geometria numa grade de 100×100.
class BrandMarkPainter extends CustomPainter {
  const BrandMarkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 100, size.height / 100);
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(0, 0, 100, 100), const Radius.circular(24)),
      Paint()..color = TdPalette.lime,
    );
    final ink = Paint()..color = TdPalette.onLime;
    final route = Path()
      ..moveTo(32, 70)
      ..lineTo(32, 56)
      ..quadraticBezierTo(32, 48, 40, 48)
      ..lineTo(60, 48)
      ..quadraticBezierTo(68, 48, 68, 40)
      ..lineTo(68, 30);
    canvas.drawPath(
      route,
      Paint()
        ..color = TdPalette.onLime
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawCircle(const Offset(32, 72), 9, ink);
    canvas.drawCircle(const Offset(68, 28), 9, ink);
    canvas.drawCircle(const Offset(68, 28), 3.5, Paint()..color = TdPalette.lime);
  }

  @override
  bool shouldRepaint(BrandMarkPainter oldDelegate) => false;
}
