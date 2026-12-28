import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Reconhecimento de texto no aparelho (ML Kit embutido no Android, Vision no iOS). Nada sai do aparelho.
abstract interface class LabelOcr {
  /// Linhas lidas na imagem, de cima para baixo. Lança [LabelOcrFailure].
  Future<List<String>> recognize(String imagePath);

  /// Fim das leituras: devolve a memória do reconhecedor. Outra leitura pode vir depois.
  Future<void> release();

  /// Apaga fotos que o plugin de câmera deixou para trás (app fechado no meio de uma leitura).
  Future<void> purgeCaptures();

  /// Abre os ajustes do app (permissão de câmera recusada).
  Future<void> openSettings();
}

class LabelOcrFailure implements Exception {
  const LabelOcrFailure();
}

class ChannelLabelOcr implements LabelOcr {
  const ChannelLabelOcr();

  static const _channel = MethodChannel('trydrive/label_ocr');

  @override
  Future<List<String>> recognize(String imagePath) async {
    try {
      final lines = await _channel.invokeListMethod<String>('recognize', {'path': imagePath});
      return lines ?? const [];
    } on PlatformException {
      throw const LabelOcrFailure();
    } on MissingPluginException {
      throw const LabelOcrFailure();
    }
  }

  @override
  Future<void> release() async {
    try {
      await _channel.invokeMethod<void>('release');
    } on Exception {
      // No iOS o reconhecedor já vive só durante a leitura.
    }
  }

  @override
  Future<void> purgeCaptures() async {
    try {
      await _channel.invokeMethod<int>('purgeCaptures');
    } on Exception {
      // Limpeza de melhor esforço: a próxima abertura tenta de novo.
    }
  }

  @override
  Future<void> openSettings() async {
    try {
      await _channel.invokeMethod<bool>('openSettings');
    } on Exception {
      // Sem ajustes disponíveis: a tela continua oferecendo a digitação.
    }
  }
}

final labelOcrProvider = Provider<LabelOcr>((ref) => const ChannelLabelOcr());

/// Por que a câmera não abriu.
enum CameraIssue {
  /// Recusada agora (pode pedir de novo ou ir aos ajustes).
  denied,

  /// Recusada antes: o sistema não pergunta mais; só pelos ajustes.
  deniedPermanently,

  /// Bloqueada por restrição do aparelho (controle parental, MDM).
  restricted,

  /// Sem câmera (simulador, aparelho sem câmera traseira) ou em uso por outro app.
  unavailable,
}

class LabelCameraFailure implements Exception {
  const LabelCameraFailure(this.issue);

  final CameraIssue issue;
}

/// Câmera traseira para fotografar uma etiqueta. Uma instância por abertura da tela.
abstract interface class LabelCamera {
  /// Pede a permissão (só agora, depois do toque em "Ler etiqueta") e liga a câmera. Lança [LabelCameraFailure].
  Future<void> open();

  Widget preview();

  /// Tira uma foto e devolve o caminho do arquivo temporário (apagar depois de ler).
  Future<String> capture();

  Future<void> close();
}

class PluginLabelCamera implements LabelCamera {
  CameraController? _controller;

  @override
  Future<void> open() async {
    final List<CameraDescription> cameras;
    try {
      cameras = await availableCameras();
    } on CameraException catch (e) {
      throw LabelCameraFailure(_issue(e.code));
    }
    if (cameras.isEmpty) {
      throw const LabelCameraFailure(CameraIssue.unavailable);
    }
    final back = cameras.firstWhere((c) => c.lensDirection == CameraLensDirection.back, orElse: () => cameras.first);
    // Sem áudio: a leitura não pede microfone.
    final controller = CameraController(back, ResolutionPreset.high, enableAudio: false);
    _controller = controller;
    try {
      await controller.initialize();
      await controller.setFlashMode(FlashMode.off);
    } on CameraException catch (e) {
      await close();
      throw LabelCameraFailure(_issue(e.code));
    }
  }

  static CameraIssue _issue(String code) => switch (code) {
    'CameraAccessDenied' => CameraIssue.denied,
    'CameraAccessDeniedWithoutPrompt' => CameraIssue.deniedPermanently,
    'CameraAccessRestricted' => CameraIssue.restricted,
    _ => CameraIssue.unavailable,
  };

  @override
  Widget preview() {
    final controller = _controller;
    return controller == null || !controller.value.isInitialized ? const SizedBox.shrink() : CameraPreview(controller);
  }

  @override
  Future<String> capture() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      throw const LabelCameraFailure(CameraIssue.unavailable);
    }
    try {
      return (await controller.takePicture()).path;
    } on CameraException {
      throw const LabelCameraFailure(CameraIssue.unavailable);
    }
  }

  @override
  Future<void> close() async {
    final controller = _controller;
    _controller = null;
    await controller?.dispose();
  }
}

final labelCameraFactoryProvider = Provider<LabelCamera Function()>((ref) => PluginLabelCamera.new);

/// Apaga a foto lida. Falha silenciosa: o arquivo está no cache temporário e é removido na próxima abertura.
Future<void> deleteCapture(String path) async {
  try {
    await File(path).delete();
  } on FileSystemException {
    // Já removido ou inacessível.
  }
}
