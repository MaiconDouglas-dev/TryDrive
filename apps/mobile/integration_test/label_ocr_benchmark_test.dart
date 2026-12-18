import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:delivery_intelligence/features/label_scan/data/label_scan_device.dart';
import 'package:delivery_intelligence/features/label_scan/domain/label_parser.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

/// Medição do OCR real no aparelho (ciclo 3.2.2) com etiquetas SINTÉTICAS desenhadas pelo próprio teste: endereços
/// de teste, nomes e documentos fictícios. Mede o tempo de reconhecimento e o acerto por campo depois do parser.
///
/// Não usa a câmera: a imagem vem de um desenho, não de uma foto. Resultados de câmera física ficam pendentes.
///
/// `flutter test integration_test/label_ocr_benchmark_test.dart -d ID_DO_APARELHO`
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('OCR de etiquetas sintéticas: tempo e acerto por campo', (tester) async {
    const ocr = ChannelLabelOcr();
    final dir = Directory.systemTemp.createTempSync('label_bench');
    final rows = <Map<String, Object?>>[];
    await tester.runAsync(() async {
      for (final sample in _samples) {
        final path = '${dir.path}/${sample.name}.png';
        File(path).writeAsBytesSync(await _render(sample));
        for (var run = 0; run < 3; run++) {
          final watch = Stopwatch()..start();
          List<String> lines;
          var failed = false;
          try {
            lines = await ocr.recognize(path);
          } on LabelOcrFailure {
            lines = const [];
            failed = true;
          }
          final ms = watch.elapsedMilliseconds;
          final reading = parseLabel(lines);
          rows.add({'sample': sample.name, 'run': run, 'ms': ms, 'failed': failed, ...sample.score(reading)});
        }
      }
    });
    dir.deleteSync(recursive: true);
    // Uma linha JSON por medição, para o relatório (sem texto da etiqueta: só nomes de amostra e acertos).
    for (final row in rows) {
      // ignore: avoid_print
      print('LABEL_BENCH ${jsonEncode(row)}');
    }
    expect(rows, isNotEmpty);
  });
}

class _Sample {
  const _Sample(this.name, this.lines, this.expected, {this.rotate = 0, this.dark = false, this.blur = 0, this.choice});

  final String name;
  final List<String> lines;

  /// Campos esperados do destinatário (null = a leitura deve pedir escolha / ser ilegível).
  final Map<String, String>? expected;
  final double rotate;
  final bool dark;
  final double blur;

  /// Esperado: a tela pede escolha entre endereços.
  final bool? choice;

  Map<String, Object?> score(LabelReading reading) {
    final exp = expected;
    if (exp == null) {
      return {
        'expect': choice == true ? 'choice' : 'unreadable',
        'ok': choice == true ? reading.needsChoice : reading.unreadable || reading.needsChoice,
      };
    }
    final got = reading.recipient?.input;
    final fields = <String, bool>{};
    for (final e in exp.entries) {
      final value = switch (e.key) {
        'street' => got?.street,
        'number' => got == null ? null : (got.noNumber ? 'S/N' : got.number),
        'complement' => got?.complement,
        'district' => got?.district,
        'city' => got?.city,
        'state' => got?.state,
        'postalCode' => got?.postalCode,
        _ => null,
      };
      fields[e.key] = _norm(value ?? '') == _norm(e.value);
    }
    return {'expect': 'fields', 'found': got != null, 'fields': fields};
  }
}

String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();

const _recipient = {
  'street': 'Rua das Flores',
  'number': '123',
  'complement': 'Apto 45',
  'district': 'Jardim Exemplo',
  'city': 'São Paulo',
  'state': 'SP',
  'postalCode': '01310100',
};

const _labelLines = [
  'REMETENTE',
  'Loja Sintetica Ltda',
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

final _samples = [
  const _Sample('limpa', _labelLines, _recipient),
  const _Sample('rotacao_8graus', _labelLines, _recipient, rotate: 8),
  const _Sample('rotacao_90graus', _labelLines, _recipient, rotate: 90),
  const _Sample('pouca_luz', _labelLines, _recipient, dark: true),
  const _Sample('desfocada', _labelLines, _recipient, blur: 2.5),
  const _Sample('ilegivel', _labelLines, null, blur: 14),
  const _Sample(
    'sn_complemento_cep_incompleto',
    [
      'Destinatário: Pessoa Teste',
      'Estrada do Sítio, S/N',
      'Casa 2 Fundos',
      'Bairro: Zona Rural',
      'Município: Cidade Teste',
      'UF: MG',
      'CEP: 3740',
    ],
    {
      'street': 'Estrada do Sítio',
      'number': 'S/N',
      'complement': 'Casa 2 Fundos',
      'district': 'Zona Rural',
      'city': 'Cidade Teste',
      'state': 'MG',
      'postalCode': '',
    },
  ),
  const _Sample(
    'dois_enderecos_sem_marcacao',
    ['Rua A, 10', 'Centro', 'Campinas - SP 13010-000', 'Rua B, 20', 'Centro', 'Campinas - SP 13010-001'],
    null,
    choice: true,
  ),
];

/// Desenha a etiqueta em 1080×1440 (proporção de foto 3:4), fonte do sistema.
Future<List<int>> _render(_Sample sample) async {
  const width = 1080.0;
  const height = 1440.0;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final background = sample.dark ? const Color(0xFF3A3A3A) : const Color(0xFFF7F5EF);
  final ink = sample.dark ? const Color(0xFF8A8A8A) : const Color(0xFF111111);
  canvas.drawRect(const Rect.fromLTWH(0, 0, width, height), Paint()..color = background);
  canvas.save();
  canvas.translate(width / 2, height / 2);
  canvas.rotate(sample.rotate * math.pi / 180);
  canvas.translate(-width / 2, -height / 2);
  if (sample.blur > 0) {
    canvas.saveLayer(null, Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: sample.blur, sigmaY: sample.blur));
  }
  var y = 140.0;
  for (final line in sample.lines) {
    final bold = line == line.toUpperCase() && !line.contains(RegExp(r'\d'));
    final painter = TextPainter(
      text: TextSpan(
        text: line,
        style: TextStyle(color: ink, fontSize: 44, fontWeight: bold ? FontWeight.w700 : FontWeight.w400),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: width - 160);
    painter.paint(canvas, Offset(80, y));
    y += painter.height + (bold ? 24 : 14);
  }
  if (sample.blur > 0) {
    canvas.restore();
  }
  canvas.restore();
  final image = await recorder.endRecording().toImage(width.toInt(), height.toInt());
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  return bytes!.buffer.asUint8List();
}
