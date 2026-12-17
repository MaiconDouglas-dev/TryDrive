import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';

/// Liga ou desliga a vibração de resposta dos componentes (preferência do aparelho em Ajustes → Sons e vibrações).
/// Sem escopo acima, a vibração fica ligada.
class TdHapticsScope extends InheritedWidget {
  const TdHapticsScope({required this.enabled, required super.child, super.key});

  final bool enabled;

  static bool enabledOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<TdHapticsScope>()?.enabled ?? true;

  /// Toque leve de confirmação, se o usuário não desligou.
  static void lightImpact(BuildContext context) {
    if (enabledOf(context)) {
      HapticFeedback.lightImpact();
    }
  }

  @override
  bool updateShouldNotify(TdHapticsScope oldWidget) => enabled != oldWidget.enabled;
}
