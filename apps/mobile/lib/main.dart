import 'package:flutter/widgets.dart' show WidgetsFlutterBinding;

import 'app/bootstrap.dart';
import 'core/config/app_config.dart';

/// Rode com `--dart-define-from-file=config/<dev|staging|prod>.json` (ver apps/mobile/README.md).
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  bootstrap(AppConfig.fromEnvironment());
}
