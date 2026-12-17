// Pós-processamento determinístico do cliente gerado pelo swagger_parser (ciclo 3.1.4).
//
// O gerador checa `null` antes de ler objetos e datas, mas não antes de ler enums:
//   platform: json.containsKey("platform") ? SessionViewPlatform.fromJson(json["platform"]) : null
// e o backend envia `null` explícito em campo opcional (contrato, docs/api/API_CONTRACTS.md). Resultado: a tela que
// recebesse um enum nulo (ex.: sessão aberta sem plataforma) quebrava. Este script acrescenta o teste de `null`.
// Roda em tool/generate_api.sh e no CI, logo depois do gerador; é idempotente.
import 'dart:io';

final _enumRead = RegExp(r'\? ([A-Z][A-Za-z0-9]*)\.fromJson\(json\["([A-Za-z0-9_]+)"\]\)');

void main(List<String> args) {
  final root = Directory(args.isEmpty ? 'lib/core/api/generated' : args.first);
  var patched = 0;
  for (final file in root.listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
    final source = file.readAsStringSync();
    final result = source.replaceAllMapped(_enumRead, (m) {
      patched++;
      return '? json["${m[2]}"] == null ? null : ${m[1]}.fromJson(json["${m[2]}"])';
    });
    if (result != source) file.writeAsStringSync(result);
  }
  stdout.writeln('Enums anuláveis protegidos: $patched');
}
