import 'package:material_ui/material_ui.dart';

import '../../../l10n/app_localizations.dart';

/// Campo de texto com rótulo visível (não só placeholder) e erro abaixo, anunciado por leitores de tela.
class TdTextField extends StatelessWidget {
  const TdTextField({
    required this.label,
    this.controller,
    this.hint,
    this.errorText,
    this.keyboardType,
    this.textInputAction,
    this.autofillHints,
    this.onSubmitted,
    this.enabled = true,
    this.focusNode,
    this.onChanged,
    this.helperText,
    this.textCapitalization = TextCapitalization.none,
    this.minLines,
    this.maxLines = 1,
    super.key,
  });

  final String label;
  final TextEditingController? controller;
  final String? hint;
  final String? errorText;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final Iterable<String>? autofillHints;
  final ValueChanged<String>? onSubmitted;
  final bool enabled;
  final FocusNode? focusNode;
  final ValueChanged<String>? onChanged;
  final String? helperText;
  final TextCapitalization textCapitalization;

  /// Texto de várias linhas (ex.: lista colada). Padrão: uma linha.
  final int? minLines;
  final int? maxLines;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    focusNode: focusNode,
    enabled: enabled,
    onChanged: onChanged,
    textCapitalization: textCapitalization,
    minLines: minLines,
    maxLines: maxLines,
    keyboardType: keyboardType,
    // E-mail: sem correção nem sugestões (o corretor trocaria letras do endereço).
    autocorrect: keyboardType != TextInputType.emailAddress,
    enableSuggestions: keyboardType != TextInputType.emailAddress,
    textInputAction: textInputAction,
    autofillHints: autofillHints,
    onSubmitted: onSubmitted,
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      errorText: errorText,
      errorMaxLines: 3,
      helperText: helperText,
      helperMaxLines: 3,
      alignLabelWithHint: (maxLines ?? 2) > 1,
    ),
  );
}

/// Senha: oculta por padrão, botão de mostrar/ocultar com rótulo acessível, sem sugestões nem correção automática.
class TdPasswordField extends StatefulWidget {
  const TdPasswordField({
    required this.label,
    this.controller,
    this.errorText,
    this.textInputAction,
    this.autofillHints = const [AutofillHints.password],
    this.onSubmitted,
    this.enabled = true,
    this.focusNode,
    this.helperText,
    super.key,
  });

  final String label;
  final TextEditingController? controller;
  final String? errorText;
  final TextInputAction? textInputAction;
  final Iterable<String> autofillHints;
  final ValueChanged<String>? onSubmitted;
  final bool enabled;
  final FocusNode? focusNode;
  final String? helperText;

  @override
  State<TdPasswordField> createState() => _TdPasswordFieldState();
}

class _TdPasswordFieldState extends State<TdPasswordField> {
  bool _visible = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return TextField(
      controller: widget.controller,
      focusNode: widget.focusNode,
      enabled: widget.enabled,
      obscureText: !_visible,
      enableSuggestions: false,
      autocorrect: false,
      keyboardType: TextInputType.visiblePassword,
      textInputAction: widget.textInputAction,
      autofillHints: widget.autofillHints,
      onSubmitted: widget.onSubmitted,
      decoration: InputDecoration(
        labelText: widget.label,
        helperText: widget.helperText,
        errorText: widget.errorText,
        errorMaxLines: 3,
        suffixIcon: IconButton(
          tooltip: _visible ? l10n.commonHidePassword : l10n.commonShowPassword,
          icon: Icon(_visible ? Icons.visibility_off_outlined : Icons.visibility_outlined),
          onPressed: widget.enabled ? () => setState(() => _visible = !_visible) : null,
        ),
      ),
    );
  }
}
