/// Versão exibida em Ajustes → Sobre. Igual à `version` do pubspec.yaml (um teste confere), sem plugin extra.
const appVersion = '0.1.0+1';

/// "0.1.0 (1)": versão e número do build.
String get appVersionLabel {
  final parts = appVersion.split('+');
  return parts.length == 2 ? '${parts[0]} (${parts[1]})' : appVersion;
}
