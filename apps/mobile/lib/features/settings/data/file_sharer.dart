import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Rect;
import 'package:share_plus/share_plus.dart';

/// Entrega um arquivo gerado em memória pela folha de compartilhamento do sistema (Salvar em Arquivos, Drive…).
/// O share_plus grava a cópia no cache temporário do app só para a entrega; o app não guarda o arquivo.
abstract interface class FileSharer {
  Future<void> shareJson(String fileName, String json, {Rect? origin});
}

final fileSharerProvider = Provider<FileSharer>((ref) => const SystemFileSharer());

class SystemFileSharer implements FileSharer {
  const SystemFileSharer();

  @override
  Future<void> shareJson(String fileName, String json, {Rect? origin}) => SharePlus.instance.share(
    ShareParams(
      files: [XFile.fromData(utf8.encode(json), mimeType: 'application/json')],
      fileNameOverrides: [fileName],
      sharePositionOrigin: origin,
    ),
  );
}
