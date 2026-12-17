import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// Cores semânticas do TryDrive no tema ativo: `TdTheme.of(context).colors.success`.
@immutable
class TdTheme extends ThemeExtension<TdTheme> {
  const TdTheme(this.colors);

  final TdColors colors;

  static TdTheme of(BuildContext context) => Theme.of(context).extension<TdTheme>()!;

  @override
  TdTheme copyWith({TdColors? colors}) => TdTheme(colors ?? this.colors);

  @override
  TdTheme lerp(TdTheme? other, double t) => t < 0.5 || other == null ? this : other;
}

/// Temas claro e escuro. Tipografia e transições ficam as nativas de cada plataforma (fonte do sistema, gesto de
/// voltar do iOS, voltar preditivo do Android); só cores, tamanhos, formas e estados vêm dos tokens.
abstract final class TdThemes {
  static ThemeData light() => _build(Brightness.light, TdPalette.light);

  static ThemeData dark() => _build(Brightness.dark, TdPalette.dark);

  static ThemeData _build(Brightness brightness, TdColors c) {
    final scheme = ColorScheme(
      brightness: brightness,
      primary: TdPalette.lime,
      onPrimary: TdPalette.onLime,
      secondary: c.accentText,
      onSecondary: c.background,
      error: c.error,
      onError: brightness == Brightness.dark ? TdPalette.onLime : Colors.white,
      surface: c.surface,
      onSurface: c.textPrimary,
      onSurfaceVariant: c.textSecondary,
      surfaceContainerHighest: c.surfaceElevated,
      outline: c.outline,
      outlineVariant: c.separator,
    );
    final base = ThemeData(brightness: brightness, colorScheme: scheme, useMaterial3: true);
    final text = base.textTheme
        .copyWith(
          displaySmall: base.textTheme.displaySmall?.copyWith(fontSize: TdType.largeTitle, fontWeight: FontWeight.w700),
          headlineMedium: base.textTheme.headlineMedium?.copyWith(fontSize: TdType.title, fontWeight: FontWeight.w700),
          headlineSmall: base.textTheme.headlineSmall?.copyWith(fontSize: TdType.headline, fontWeight: FontWeight.w600),
          titleLarge: base.textTheme.titleLarge?.copyWith(fontSize: TdType.section, fontWeight: FontWeight.w600),
          titleMedium: base.textTheme.titleMedium?.copyWith(fontSize: TdType.body, fontWeight: FontWeight.w600),
          bodyLarge: base.textTheme.bodyLarge?.copyWith(fontSize: TdType.body),
          bodyMedium: base.textTheme.bodyMedium?.copyWith(fontSize: TdType.secondary),
          bodySmall: base.textTheme.bodySmall?.copyWith(fontSize: TdType.caption),
          labelLarge: base.textTheme.labelLarge?.copyWith(fontSize: TdType.body, fontWeight: FontWeight.w600),
        )
        .apply(bodyColor: c.textPrimary, displayColor: c.textPrimary);
    final controlShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(TdRadius.control));
    const controlSize = Size(tdMinTouchTarget, 52);
    final fieldBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(TdRadius.control),
      borderSide: BorderSide(color: c.fieldOutline),
    );
    return base.copyWith(
      scaffoldBackgroundColor: c.background,
      canvasColor: c.background,
      textTheme: text,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      splashFactory: InkSparkle.constantTurbulenceSeedSplashFactory,
      extensions: [TdTheme(c)],
      appBarTheme: AppBarTheme(
        backgroundColor: c.background,
        foregroundColor: c.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        titleTextStyle: text.titleMedium,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: TdPalette.lime,
          foregroundColor: TdPalette.onLime,
          disabledBackgroundColor: c.surfaceElevated,
          disabledForegroundColor: c.textSecondary,
          minimumSize: controlSize,
          shape: controlShape,
          textStyle: text.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: c.textPrimary,
          backgroundColor: c.surface,
          disabledForegroundColor: c.textSecondary,
          side: BorderSide(color: c.separator),
          minimumSize: controlSize,
          shape: controlShape,
          textStyle: text.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: c.accentText,
          disabledForegroundColor: c.textSecondary,
          minimumSize: const Size(tdMinTouchTarget, tdMinTouchTarget),
          shape: controlShape,
          textStyle: text.labelLarge?.copyWith(fontSize: TdType.secondary),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: c.textPrimary,
          minimumSize: const Size(tdMinTouchTarget, tdMinTouchTarget),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: TdSpace.md, vertical: TdSpace.md),
        border: fieldBorder,
        enabledBorder: fieldBorder,
        focusedBorder: fieldBorder.copyWith(borderSide: BorderSide(color: c.accentText, width: 2)),
        errorBorder: fieldBorder.copyWith(borderSide: BorderSide(color: c.error)),
        focusedErrorBorder: fieldBorder.copyWith(borderSide: BorderSide(color: c.error, width: 2)),
        labelStyle: TextStyle(color: c.textSecondary),
        floatingLabelStyle: TextStyle(color: c.accentText),
        hintStyle: TextStyle(color: c.textSecondary),
        errorStyle: TextStyle(color: c.error, fontSize: TdType.caption),
      ),
      dividerTheme: DividerThemeData(color: c.separator, thickness: 0.5, space: 0.5),
      listTileTheme: ListTileThemeData(
        tileColor: c.surface,
        iconColor: c.textSecondary,
        textColor: c.textPrimary,
        minTileHeight: 52,
        contentPadding: const EdgeInsets.symmetric(horizontal: TdSpace.md),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: c.accentText,
        linearTrackColor: c.separator,
        circularTrackColor: c.separator, // trilho visível: o arco sozinho some em alguns quadros
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.surfaceElevated,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: c.outline,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(TdRadius.sheet))),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.surfaceElevated,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(TdRadius.group)),
        titleTextStyle: text.titleLarge,
        contentTextStyle: text.bodyLarge?.copyWith(color: c.textSecondary),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: c.surfaceElevated,
        contentTextStyle: text.bodyMedium?.copyWith(color: c.textPrimary),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(TdRadius.control)),
      ),
    );
  }
}
