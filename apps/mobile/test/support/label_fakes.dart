import 'dart:async';
import 'dart:io';

import 'package:delivery_intelligence/features/label_scan/data/label_scan_device.dart';
import 'package:material_ui/material_ui.dart';

/// Câmera falsa: nenhuma permissão real; cada abertura e fechamento fica registrado.
class FakeCamera implements LabelCamera {
  FakeCamera(this.owner);

  final FakeCameras owner;
  bool closed = false;

  @override
  Future<void> open() async {
    owner.opened++;
    final live = owner.opened - owner.closed;
    owner.maxLive = live > owner.maxLive ? live : owner.maxLive;
    owner.log.add('open');
    await owner.gate?.future;
    final issue = owner.issue;
    if (issue != null) {
      throw LabelCameraFailure(issue);
    }
  }

  @override
  Widget preview() => const ColoredBox(color: Color(0xFF202020), child: SizedBox.expand());

  @override
  Future<String> capture() async {
    await owner.captureGate?.future;
    if (owner.captureFails) {
      throw const LabelCameraFailure(CameraIssue.unavailable);
    }
    final file = File('${owner.dir.path}/CAP_${owner.captures.length}.jpg')..writeAsBytesSync([0xFF, 0xD8]);
    owner.captures.add(file.path);
    return file.path;
  }

  @override
  Future<void> close() async {
    if (!closed) {
      closed = true;
      await owner.closeGate?.future;
      owner.closed++;
      owner.log.add('close');
    }
  }
}

class FakeCameras {
  FakeCameras(this.dir);

  final Directory dir;
  CameraIssue? issue;

  /// Segura a abertura, como o diálogo de permissão do sistema.
  Completer<void>? gate;

  /// Segura a foto (`takePicture` ainda sem resposta) e a liberação da câmera.
  Completer<void>? captureGate;
  Completer<void>? closeGate;
  bool captureFails = false;
  final log = <String>[];
  int opened = 0;
  int closed = 0;

  /// Câmeras abertas ao mesmo tempo (o máximo visto).
  int maxLive = 0;
  final captures = <String>[];
}

/// OCR falso: devolve as linhas de uma etiqueta sintética, ou espera até ser liberado.
class FakeOcr implements LabelOcr {
  List<String> lines = const [];
  bool fail = false;
  Completer<void>? gate;
  int purged = 0;
  int released = 0;
  int settingsOpened = 0;
  final seen = <String>[];

  /// Reconhecimentos ao mesmo tempo (o máximo visto).
  int running = 0;
  int maxRunning = 0;

  @override
  Future<void> release() async => released++;

  @override
  Future<List<String>> recognize(String imagePath) async {
    seen.add(imagePath);
    running++;
    maxRunning = running > maxRunning ? running : maxRunning;
    try {
      await gate?.future;
    } finally {
      running--;
    }
    if (fail) {
      throw const LabelOcrFailure();
    }
    return lines;
  }

  @override
  Future<void> purgeCaptures() async => purged++;

  @override
  Future<void> openSettings() async => settingsOpened++;
}
