#!/usr/bin/env bash
# Regenera o cliente Dart (lib/core/api/generated) a partir de docs/api/openapi.json.
# O contrato é gerado pelo backend: cd services/backend && ./mvnw -B verify -Dit.test=OpenApiExportIT \
#   -Dtest=NoSuchTest -Dsurefire.failIfNoSpecifiedTests=false -Dopenapi.export=true
# Gerador: swagger_parser (versão exata em pubspec.yaml), config em swagger_parser.yaml. Não editar o gerado à mão.
set -euo pipefail
cd "$(dirname "$0")/.."
rm -rf lib/core/api/generated
flutter pub get >/dev/null
dart run swagger_parser
# O gerador não checa null antes de ler enum; o backend envia null explícito (ver o script).
dart run tool/patch_nullable_enums.dart
echo "Cliente regenerado. Rode: flutter analyze && flutter test"
