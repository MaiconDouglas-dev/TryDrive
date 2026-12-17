import 'package:material_ui/material_ui.dart';

/// Tokens visuais do TryDrive (docs/architecture/DESIGN_SYSTEM.md). Só valores: nenhuma regra de negócio aqui.
/// Telas não usam cores, tamanhos ou durações literais; usam estes tokens via [TdTheme] e [ThemeData].
abstract final class TdPalette {
  static const lime = Color(0xFFC6F432);
  static const onLime = Color(0xFF111113);

  static const dark = TdColors(
    background: Color(0xFF0D0D0F),
    surface: Color(0xFF1C1C1E),
    surfaceElevated: Color(0xFF2C2C2E),
    textPrimary: Color(0xFFFFFFFF),
    textSecondary: Color(0xFFA1A1AA),
    accentText: lime,
    outline: Color(0xFF8E8E93),
    fieldOutline: Color(0xFF6C6C70),
    separator: Color(0xFF38383A),
    success: Color(0xFF34C759),
    warning: Color(0xFFFF9F0A),
    error: Color(0xFFFF453A),
  );

  /// Claro: verde, laranja e vermelho escurecidos e texto de destaque oliva para passar 4,5:1 (WCAG AA) sobre o fundo;
  /// o verde-limão não é usado como texto no tema claro (1,28:1 sobre branco).
  static const light = TdColors(
    background: Color(0xFFF5F5F7),
    surface: Color(0xFFFFFFFF),
    surfaceElevated: Color(0xFFFFFFFF),
    textPrimary: Color(0xFF111113),
    textSecondary: Color(0xFF606066),
    accentText: Color(0xFF4A6B00),
    outline: Color(0xFF8A8A90),
    fieldOutline: Color(0xFF929296),
    separator: Color(0xFFE3E3E8),
    success: Color(0xFF1E7F35),
    warning: Color(0xFFA35100),
    error: Color(0xFFC8102E),
  );
}

@immutable
class TdColors {
  const TdColors({
    required this.background,
    required this.surface,
    required this.surfaceElevated,
    required this.textPrimary,
    required this.textSecondary,
    required this.accentText,
    required this.outline,
    required this.fieldOutline,
    required this.separator,
    required this.success,
    required this.warning,
    required this.error,
  });

  final Color background;
  final Color surface;
  final Color surfaceElevated;
  final Color textPrimary;
  final Color textSecondary;

  /// Texto/ícone de destaque sobre o fundo (links, valores em evidência). Nunca o verde-limão no tema claro.
  final Color accentText;

  /// Ícones e indicadores discretos (setas, bordas de botões secundários).
  final Color outline;

  /// Borda de campos em repouso: mais leve que [outline], ainda ≥ 3:1 com a superfície (WCAG 1.4.11).
  /// Escuro #6C6C70 sobre #1C1C1E = 3,25:1; claro #929296 sobre branco = 3,10:1. O foco usa 2 px no destaque.
  final Color fieldOutline;

  /// Linhas divisórias de listas agrupadas (decorativas).
  final Color separator;
  final Color success;
  final Color warning;
  final Color error;
}

/// Escala de espaçamento: 4, 8, 12, 16, 20, 24, 32, 40, 48.
abstract final class TdSpace {
  static const xxs = 4.0;
  static const xs = 8.0;
  static const sm = 12.0;
  static const md = 16.0;
  static const lg = 20.0;
  static const xl = 24.0;
  static const xxl = 32.0;
  static const xxxl = 40.0;
  static const huge = 48.0;

  /// Margem lateral das telas.
  static const screen = xl;
}

abstract final class TdRadius {
  static const small = 10.0;
  static const control = 14.0;
  static const group = 18.0;
  static const sheet = 26.0;
}

/// Hierarquia tipográfica (pt, escalonada pelo tamanho de texto do sistema). Fonte: a do sistema em cada plataforma.
abstract final class TdType {
  static const largeTitle = 34.0;
  static const title = 28.0;
  static const headline = 22.0;
  static const section = 20.0;
  static const body = 17.0;
  static const secondary = 15.0;
  static const caption = 13.0;
}

/// Durações curtas (150–300 ms). Com "reduzir movimento" ligado, viram zero.
abstract final class TdMotion {
  static const quick = Duration(milliseconds: 150);
  static const standard = Duration(milliseconds: 220);
  static const emphasized = Duration(milliseconds: 300);

  static Duration of(BuildContext context, Duration duration) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;
}

/// Alvo de toque mínimo (48 dp atende Android e supera os 44 pt do iOS).
const double tdMinTouchTarget = 48;
